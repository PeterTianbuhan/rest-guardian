import Cocoa
import Foundation

final class MenuBarController: NSObject {
    var onAddOneMinute: (() -> Void)?
    var onTogglePause: (() -> Void)?
    var onRestNow: (() -> Void)?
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
        popover.contentSize = MenuPopoverViewController.size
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
        contentController.onOpenSettings = { [weak self] in
            self?.closePopover()
            self?.onOpenSettings?()
        }
        contentController.onQuit = { [weak self] in
            self?.onQuit?()
        }
    }

    func update(snapshot: GuardianSnapshot) {
        updateStatusButton(snapshot: snapshot)
        contentController.update(snapshot: snapshot)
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

/// What you open the menu for: how long is left, and the three things you can do about it.
/// Everything you set once lives behind the gear.
final class MenuPopoverViewController: NSViewController {
    static let size = NSSize(width: 268, height: 148)

    var onAddOneMinute: (() -> Void)?
    var onTogglePause: (() -> Void)?
    var onRestNow: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    private let timerLabel = NSTextField(labelWithString: "25:00")
    private let captionLabel = NSTextField(labelWithString: "until rest")
    private let gearButton = NSButton()

    private lazy var addOneButton = QuietButton("+1 min", tone: .adaptive, height: 30, target: self, action: #selector(handleAddOne))
    private lazy var pauseButton = QuietButton("Pause", tone: .adaptive, height: 30, target: self, action: #selector(handlePause))
    private lazy var restButton = QuietButton("Rest now", tone: .adaptive, height: 30, target: self, action: #selector(handleRest))

    private var latestSnapshot: GuardianSnapshot?

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        self.view = root

        timerLabel.font = Dusk.digits(46, .light)
        timerLabel.textColor = .labelColor

        captionLabel.font = Dusk.digits(12.5, .regular)
        captionLabel.textColor = .secondaryLabelColor

        if let gear = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings") {
            gearButton.image = gear.withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) ?? gear
        }
        gearButton.isBordered = false
        gearButton.contentTintColor = .tertiaryLabelColor
        gearButton.target = self
        gearButton.action = #selector(handleGear)

        let actionRow = NSStackView(views: [addOneButton, pauseButton, restButton])
        actionRow.orientation = .horizontal
        actionRow.distribution = .fillEqually
        actionRow.spacing = 6

        for subview in [timerLabel, captionLabel, gearButton, actionRow] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(subview)
        }

        NSLayoutConstraint.activate([
            timerLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            timerLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),

            captionLabel.topAnchor.constraint(equalTo: timerLabel.bottomAnchor, constant: -3),
            captionLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 19),

            gearButton.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            gearButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            actionRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            actionRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            actionRow.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16)
        ])

        if let snapshot = latestSnapshot {
            apply(snapshot: snapshot)
        }
    }

    func update(snapshot: GuardianSnapshot) {
        latestSnapshot = snapshot
        guard isViewLoaded else { return }
        apply(snapshot: snapshot)
    }

    private func apply(snapshot: GuardianSnapshot) {
        var warm = false
        switch snapshot.mode {
        case .work:
            warm = snapshot.isApproachingRest
            timerLabel.stringValue = formatClock(snapshot.remainingSeconds)
            captionLabel.stringValue = snapshot.isIdleRecovering
                ? "away · \(snapshot.idleRecoveredSessionSeconds / 60) min recovered"
                : "until rest"
        case .windingDown:
            warm = true
            timerLabel.stringValue = "\(snapshot.windDownRemainingSeconds)s"
            captionLabel.stringValue = "finish your thought"
        case .rest:
            timerLabel.stringValue = formatClock(snapshot.restElapsedSeconds)
            captionLabel.stringValue = "resting"
        case .pause:
            timerLabel.stringValue = formatClock(snapshot.remainingSeconds)
            captionLabel.stringValue = "paused"
        case .deferred:
            timerLabel.stringValue = "00:00"
            captionLabel.stringValue = "rest waits · \((snapshot.deferralReason ?? "busy").lowercased())"
        }
        captionLabel.textColor = warm ? Dusk.ember : .secondaryLabelColor

        addOneButton.isEnabled = (snapshot.mode == .work || snapshot.mode == .windingDown) && snapshot.workExtensionHeadroomSeconds >= 60
        pauseButton.title = snapshot.mode == .pause ? "Resume" : "Pause"
        pauseButton.isEnabled = snapshot.mode == .work || snapshot.mode == .pause
        restButton.isEnabled = snapshot.mode != .rest
    }

    @objc private func handleGear() {
        let menu = NSMenu()
        let settings = NSMenuItem(title: "Settings…", action: #selector(handleSettings), keyEquivalent: ",")
        settings.target = self
        let quit = NSMenuItem(title: "Quit Rest Guardian", action: #selector(handleQuit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(settings)
        menu.addItem(quit)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: gearButton.bounds.maxY + 6), in: gearButton)
    }

    @objc private func handleAddOne() { onAddOneMinute?() }
    @objc private func handlePause() { onTogglePause?() }
    @objc private func handleRest() { onRestNow?() }
    @objc private func handleSettings() { onOpenSettings?() }
    @objc private func handleQuit() { onQuit?() }
}
