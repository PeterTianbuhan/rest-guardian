import Cocoa
import Foundation

final class MenuBarController: NSObject {
    var onAddOneMinute: (() -> Void)?
    var onTogglePause: (() -> Void)?
    var onRestNow: (() -> Void)?
    var onToggleSmartDefer: ((Bool) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let contentController = MenuPopoverViewController()
    private var eventMonitor: Any?

    override init() {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover)
        }

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 284, height: 248)
        popover.contentViewController = contentController

        contentController.onAddOneMinute = { [weak self] in
            self?.onAddOneMinute?()
        }
        contentController.onTogglePause = { [weak self] in
            self?.closePopover()
            self?.onTogglePause?()
        }
        contentController.onRestNow = { [weak self] in
            self?.closePopover()
            self?.onRestNow?()
        }
        contentController.onToggleSmartDefer = { [weak self] enabled in
            self?.onToggleSmartDefer?(enabled)
        }
        contentController.onOpenSettings = { [weak self] in
            self?.closePopover()
            self?.onOpenSettings?()
        }
        contentController.onQuit = { [weak self] in
            self?.onQuit?()
        }
    }

    func update(snapshot: GuardianSnapshot, smartDeferEnabled: Bool) {
        updateStatusButton(snapshot: snapshot)
        contentController.update(snapshot: snapshot, smartDeferEnabled: smartDeferEnabled)
    }

    func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
        removeEventMonitor()
    }

    private func updateStatusButton(snapshot: GuardianSnapshot) {
        guard let button = statusItem.button else { return }

        let symbolName: String
        let text: String
        var tintColor: NSColor? = nil

        switch snapshot.mode {
        case .work:
            if snapshot.isIdleRecovering {
                symbolName = "sparkles"
                text = " \(formatClock(snapshot.remainingSeconds))"
                tintColor = NSColor.systemTeal
            } else if snapshot.isApproachingRest {
                symbolName = "sun.haze.fill"
                text = " \(formatClock(snapshot.remainingSeconds))"
                tintColor = NSColor.systemOrange
            } else {
                symbolName = "circle.inset.filled"
                text = " \(formatClock(snapshot.remainingSeconds))"
            }
        case .windingDown:
            symbolName = "sunset.fill"
            text = " \(snapshot.windDownRemainingSeconds)s"
            tintColor = NSColor.systemOrange
        case .rest:
            symbolName = "leaf.fill"
            text = " \(formatClock(snapshot.restElapsedSeconds))"
            tintColor = NSColor.systemGreen
        case .pause:
            symbolName = "pause.circle.fill"
            text = " \(formatClock(snapshot.remainingSeconds))"
            tintColor = NSColor.systemYellow
        case .deferred:
            symbolName = "mic.fill"
            text = " Defer"
            tintColor = NSColor.systemPurple
        }

        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Rest Guardian") {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            let configured = image.withSymbolConfiguration(config) ?? image
            configured.isTemplate = (tintColor == nil)
            button.image = configured
        }
        button.contentTintColor = tintColor
        button.title = text
    }

    @objc private func togglePopover() {
        if popover.isShown {
            closePopover()
            return
        }
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        installEventMonitor()
    }

    private func installEventMonitor() {
        removeEventMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePopover()
        }
    }

    private func removeEventMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}

private final class MenuPopoverViewController: NSViewController {
    var onAddOneMinute: (() -> Void)?
    var onTogglePause: (() -> Void)?
    var onRestNow: (() -> Void)?
    var onToggleSmartDefer: ((Bool) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    private let statusDot = NSView()
    private let statusTitleLabel = NSTextField(labelWithString: "FOCUS")
    private let contextBadgeLabel = NSTextField(labelWithString: "")
    private let timerLabel = NSTextField(labelWithString: "25:00")
    private let sublineLabel = NSTextField(labelWithString: "Continuous cap 00:00 / 50:00")
    private let progressTrack = NSView()
    private let progressFill = NSView()
    private var progressFillWidthConstraint: NSLayoutConstraint?

    private let addOneButton = NSButton(title: "+1m", target: nil, action: nil)
    private let pauseButton = NSButton(title: "Pause", target: nil, action: nil)
    private let restButton = NSButton(title: "Rest", target: nil, action: nil)
    private let smartDeferSwitch = NSSwitch()

    private var latestSnapshot: GuardianSnapshot?
    private var latestSmartDefer = true

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 284, height: 248))
        self.view = root

        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 3.5
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 7),
            statusDot.heightAnchor.constraint(equalToConstant: 7)
        ])

        statusTitleLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
        statusTitleLabel.textColor = .secondaryLabelColor

        contextBadgeLabel.font = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        contextBadgeLabel.textColor = .tertiaryLabelColor
        contextBadgeLabel.alignment = .right
        contextBadgeLabel.lineBreakMode = .byTruncatingTail

        let headerRow = NSStackView(views: [statusDot, statusTitleLabel, flexibleSpacer(), contextBadgeLabel])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 6

        timerLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 34, weight: .semibold)
        timerLabel.textColor = .labelColor

        sublineLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        sublineLabel.textColor = .secondaryLabelColor

        progressTrack.wantsLayer = true
        progressTrack.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        progressTrack.layer?.cornerRadius = 2
        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.heightAnchor.constraint(equalToConstant: 4).isActive = true

        progressFill.wantsLayer = true
        progressFill.layer?.backgroundColor = NSColor.labelColor.cgColor
        progressFill.layer?.cornerRadius = 2
        progressFill.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.addSubview(progressFill)

        let widthConstraint = progressFill.widthAnchor.constraint(equalToConstant: 0)
        progressFillWidthConstraint = widthConstraint
        NSLayoutConstraint.activate([
            progressFill.leadingAnchor.constraint(equalTo: progressTrack.leadingAnchor),
            progressFill.topAnchor.constraint(equalTo: progressTrack.topAnchor),
            progressFill.bottomAnchor.constraint(equalTo: progressTrack.bottomAnchor),
            widthConstraint
        ])

        configureActionButton(addOneButton, action: #selector(handleAddOne))
        configureActionButton(pauseButton, action: #selector(handlePause))
        configureActionButton(restButton, action: #selector(handleRest))

        let actionRow = NSStackView(views: [addOneButton, pauseButton, restButton])
        actionRow.orientation = .horizontal
        actionRow.distribution = .fillEqually
        actionRow.spacing = 6

        let divider = NSBox()
        divider.boxType = .separator

        let deferLabel = NSTextField(labelWithString: "Smart defer (calls & media)")
        deferLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        deferLabel.textColor = .labelColor

        smartDeferSwitch.controlSize = .mini
        smartDeferSwitch.target = self
        smartDeferSwitch.action = #selector(handleSmartDeferToggle)

        let deferRow = NSStackView(views: [deferLabel, flexibleSpacer(), smartDeferSwitch])
        deferRow.orientation = .horizontal
        deferRow.alignment = .centerY

        let settingsBtn = subtleLinkButton("Settings...", action: #selector(handleSettings))
        let quitBtn = subtleLinkButton("Quit", action: #selector(handleQuit))
        let footerRow = NSStackView(views: [settingsBtn, flexibleSpacer(), quitBtn])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY

        let mainStack = NSStackView(views: [
            headerRow,
            timerLabel,
            sublineLabel,
            progressTrack,
            actionRow,
            divider,
            deferRow,
            footerRow
        ])
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 10
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.setCustomSpacing(4, after: timerLabel)
        mainStack.setCustomSpacing(12, after: progressTrack)
        mainStack.setCustomSpacing(10, after: actionRow)

        root.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            mainStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            headerRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            progressTrack.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            actionRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            divider.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            deferRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            footerRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor)
        ])

        if let snapshot = latestSnapshot {
            apply(snapshot: snapshot, smartDeferEnabled: latestSmartDefer)
        }
    }

    func update(snapshot: GuardianSnapshot, smartDeferEnabled: Bool) {
        latestSnapshot = snapshot
        latestSmartDefer = smartDeferEnabled
        guard isViewLoaded else { return }
        apply(snapshot: snapshot, smartDeferEnabled: smartDeferEnabled)
    }

    private func apply(snapshot: GuardianSnapshot, smartDeferEnabled: Bool) {
        smartDeferSwitch.state = smartDeferEnabled ? .on : .off

        let dotColor: NSColor
        switch snapshot.mode {
        case .work:
            statusTitleLabel.stringValue = snapshot.isIdleRecovering ? "AUTO RECOVERING" : "FOCUS"
            dotColor = snapshot.isIdleRecovering ? .systemTeal : (snapshot.isApproachingRest ? .systemOrange : .systemBlue)
            timerLabel.stringValue = formatClock(snapshot.remainingSeconds)
            let capMinutes = snapshot.maxWorkSeconds / 60
            let usedMinutes = snapshot.continuousWorkSeconds / 60
            sublineLabel.stringValue = "Continuous \(usedMinutes)m / \(capMinutes)m cap"
            contextBadgeLabel.stringValue = snapshot.isIdleRecovering
                ? "+\(snapshot.idleRecoveredSessionSeconds / 60)m recovered"
                : (snapshot.isApproachingRest ? "Wrapping up soon" : "")
        case .windingDown:
            statusTitleLabel.stringValue = "WINDING DOWN"
            dotColor = .systemOrange
            timerLabel.stringValue = "\(snapshot.windDownRemainingSeconds)s"
            sublineLabel.stringValue = "Pause typing 3s to rest immediately"
            contextBadgeLabel.stringValue = "Soft landing"
        case .rest:
            statusTitleLabel.stringValue = "RESTING"
            dotColor = .systemGreen
            timerLabel.stringValue = formatClock(snapshot.restElapsedSeconds)
            let remainingLock = max(0, snapshot.minimumRestSeconds - snapshot.restElapsedSeconds)
            sublineLabel.stringValue = remainingLock == 0
                ? "Minimum rest complete — return anytime"
                : "Unlocks in \(formatClock(remainingLock))"
            contextBadgeLabel.stringValue = ""
        case .pause:
            statusTitleLabel.stringValue = "PAUSED"
            dotColor = .systemYellow
            timerLabel.stringValue = formatClock(snapshot.remainingSeconds)
            sublineLabel.stringValue = "Recovering 5m per 1m paused (+\(snapshot.pauseRecoveredSeconds / 60)m)"
            contextBadgeLabel.stringValue = ""
        case .deferred:
            statusTitleLabel.stringValue = "DEFERRED"
            dotColor = .systemPurple
            timerLabel.stringValue = "00:00"
            sublineLabel.stringValue = "Waiting for session to end"
            contextBadgeLabel.stringValue = snapshot.deferralReason ?? "Busy"
        }

        statusDot.layer?.backgroundColor = dotColor.cgColor
        progressFill.layer?.backgroundColor = dotColor.cgColor

        let progressRatio: CGFloat
        if snapshot.mode == .rest {
            progressRatio = snapshot.minimumRestSeconds > 0
                ? min(1, CGFloat(snapshot.restElapsedSeconds) / CGFloat(snapshot.minimumRestSeconds))
                : 1
        } else {
            progressRatio = snapshot.maxWorkSeconds > 0
                ? min(1, CGFloat(snapshot.continuousWorkSeconds) / CGFloat(snapshot.maxWorkSeconds))
                : 0
        }
        let trackWidth: CGFloat = 252
        progressFillWidthConstraint?.constant = trackWidth * progressRatio

        addOneButton.isEnabled = (snapshot.mode == .work || snapshot.mode == .windingDown) && snapshot.workExtensionHeadroomSeconds >= 60
        pauseButton.title = snapshot.mode == .pause ? "Resume" : "Pause"
        pauseButton.isEnabled = snapshot.mode == .work || snapshot.mode == .pause
        restButton.isEnabled = snapshot.mode != .rest
    }

    private func configureActionButton(_ button: NSButton, action: Selector) {
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        button.target = self
        button.action = action
    }

    private func subtleLinkButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    private func flexibleSpacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    @objc private func handleAddOne() { onAddOneMinute?() }
    @objc private func handlePause() { onTogglePause?() }
    @objc private func handleRest() { onRestNow?() }
    @objc private func handleSmartDeferToggle() { onToggleSmartDefer?(smartDeferSwitch.state == .on) }
    @objc private func handleSettings() { onOpenSettings?() }
    @objc private func handleQuit() { onQuit?() }
}
