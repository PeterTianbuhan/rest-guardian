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
        popover.contentSize = NSSize(width: 284, height: 246)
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

        let glyph: StatusGlyph.Kind
        let text: String
        var tint: NSColor? = nil

        switch snapshot.mode {
        case .work:
            let session = CGFloat(max(1, snapshot.sessionSeconds))
            glyph = .ring(remaining: CGFloat(snapshot.remainingSeconds) / session)
            text = " \(formatClock(snapshot.remainingSeconds))"
            if snapshot.isApproachingRest { tint = Dusk.ember }
        case .windingDown:
            glyph = .ring(remaining: 0)
            text = " \(snapshot.windDownRemainingSeconds)s"
            tint = Dusk.ember
        case .rest:
            glyph = .moon
            text = " \(formatClock(snapshot.restElapsedSeconds))"
        case .pause:
            glyph = .pause
            text = " \(formatClock(snapshot.remainingSeconds))"
        case .deferred:
            glyph = .waiting
            text = " Later"
        }

        button.image = StatusGlyph.image(glyph, tint: tint)
        button.contentTintColor = tint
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

final class MenuPopoverViewController: NSViewController {
    var onAddOneMinute: (() -> Void)?
    var onTogglePause: (() -> Void)?
    var onRestNow: (() -> Void)?
    var onToggleSmartDefer: ((Bool) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    private let statusTitleLabel = NSTextField(labelWithString: "Focus")
    private let contextBadgeLabel = NSTextField(labelWithString: "")
    private let timerLabel = NSTextField(labelWithString: "25:00")
    private let sublineLabel = NSTextField(labelWithString: "Continuous cap 00:00 / 50:00")
    private let progressTrack = NSView()
    private let progressFill = NSView()
    private var progressFillWidthConstraint: NSLayoutConstraint?

    private lazy var addOneButton = QuietButton("+1 min", tone: .adaptive, height: 30, target: self, action: #selector(handleAddOne))
    private lazy var pauseButton = QuietButton("Pause", tone: .adaptive, height: 30, target: self, action: #selector(handlePause))
    private lazy var restButton = QuietButton("Rest now", tone: .adaptive, height: 30, target: self, action: #selector(handleRest))
    private let smartDeferSwitch = NSSwitch()

    private var latestSnapshot: GuardianSnapshot?
    private var latestSmartDefer = true

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 284, height: 246))
        self.view = root

        statusTitleLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        statusTitleLabel.textColor = .secondaryLabelColor

        contextBadgeLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        contextBadgeLabel.textColor = .tertiaryLabelColor
        contextBadgeLabel.alignment = .right
        contextBadgeLabel.lineBreakMode = .byTruncatingTail

        let headerRow = NSStackView(views: [statusTitleLabel, flexibleSpacer(), contextBadgeLabel])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 6

        timerLabel.font = Dusk.digits(44, .light)
        timerLabel.textColor = .labelColor

        sublineLabel.font = Dusk.digits(12, .regular)
        sublineLabel.textColor = .secondaryLabelColor

        progressTrack.wantsLayer = true
        progressTrack.layer?.cornerRadius = 1
        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.heightAnchor.constraint(equalToConstant: 2).isActive = true

        progressFill.wantsLayer = true
        progressFill.layer?.cornerRadius = 1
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

        let actionRow = NSStackView(views: [addOneButton, pauseButton, restButton])
        actionRow.orientation = .horizontal
        actionRow.distribution = .fillEqually
        actionRow.spacing = 6

        let divider = NSBox()
        divider.boxType = .separator

        let deferLabel = NSTextField(labelWithString: "Wait out calls and videos")
        deferLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        deferLabel.textColor = .labelColor

        smartDeferSwitch.controlSize = .mini
        smartDeferSwitch.target = self
        smartDeferSwitch.action = #selector(handleSmartDeferToggle)

        let deferRow = NSStackView(views: [deferLabel, flexibleSpacer(), smartDeferSwitch])
        deferRow.orientation = .horizontal
        deferRow.alignment = .centerY

        let settingsBtn = subtleLinkButton("Settings…", action: #selector(handleSettings))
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
        mainStack.setCustomSpacing(2, after: headerRow)
        mainStack.setCustomSpacing(0, after: timerLabel)
        mainStack.setCustomSpacing(12, after: sublineLabel)
        mainStack.setCustomSpacing(16, after: progressTrack)
        mainStack.setCustomSpacing(14, after: actionRow)

        root.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            mainStack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -12),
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

        var warm = false
        switch snapshot.mode {
        case .work:
            warm = snapshot.isApproachingRest
            statusTitleLabel.stringValue = snapshot.isIdleRecovering ? "Away" : "Focus"
            timerLabel.stringValue = formatClock(snapshot.remainingSeconds)
            sublineLabel.stringValue = "\(snapshot.continuousWorkSeconds / 60) of \(snapshot.maxWorkSeconds / 60) min since your last rest"
            contextBadgeLabel.stringValue = snapshot.isIdleRecovering
                ? "\(snapshot.idleRecoveredSessionSeconds / 60) min recovered"
                : (warm ? "Rest soon" : "")
        case .windingDown:
            warm = true
            statusTitleLabel.stringValue = "Winding down"
            timerLabel.stringValue = "\(snapshot.windDownRemainingSeconds)s"
            sublineLabel.stringValue = "Finish your thought"
            contextBadgeLabel.stringValue = ""
        case .rest:
            statusTitleLabel.stringValue = "Resting"
            timerLabel.stringValue = formatClock(snapshot.restElapsedSeconds)
            let remainingLock = max(0, snapshot.minimumRestSeconds - snapshot.restElapsedSeconds)
            sublineLabel.stringValue = remainingLock == 0
                ? "Come back whenever you like"
                : "Unlocks in \(formatClock(remainingLock))"
            contextBadgeLabel.stringValue = ""
        case .pause:
            statusTitleLabel.stringValue = "Paused"
            timerLabel.stringValue = formatClock(snapshot.remainingSeconds)
            sublineLabel.stringValue = "\(snapshot.pauseRecoveredSeconds / 60) min of focus back so far"
            contextBadgeLabel.stringValue = ""
        case .deferred:
            statusTitleLabel.stringValue = "Rest can wait"
            timerLabel.stringValue = "00:00"
            sublineLabel.stringValue = "Starts when you're free"
            contextBadgeLabel.stringValue = snapshot.deferralReason ?? ""
        }

        // Layer colours do not follow the system appearance on their own; resolve them here.
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            progressTrack.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
            progressFill.layer?.backgroundColor = (warm ? Dusk.ember : NSColor.labelColor.withAlphaComponent(0.85)).cgColor
        }
        statusTitleLabel.textColor = warm ? Dusk.ember : .secondaryLabelColor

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

    private func subtleLinkButton(_ title: String, action: Selector) -> NSButton {
        QuietButton(title, tone: .plain, height: 20, target: self, action: action)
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
