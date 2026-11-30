import Cocoa
import QuartzCore

/// Ambient screen-edge warm glow shown in the final 2 minutes before rest.
final class EdgeGlowController {
    private var windows: [NSWindow] = []
    private var isVisible = false

    func setVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        if visible {
            show()
        } else {
            hide()
        }
    }

    private func show() {
        hide()
        for screen in NSScreen.screens {
            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.ignoresMouseEvents = true

            let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            root.wantsLayer = true

            let borderLayer = CALayer()
            borderLayer.frame = root.bounds
            borderLayer.borderWidth = 4
            borderLayer.borderColor = NSColor.systemOrange.withAlphaComponent(0.32).cgColor
            borderLayer.shadowColor = NSColor.systemOrange.cgColor
            borderLayer.shadowOpacity = 0.45
            borderLayer.shadowRadius = 18
            borderLayer.shadowOffset = .zero

            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 0.25
            pulse.toValue = 0.85
            pulse.duration = 2.6
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            borderLayer.add(pulse, forKey: "ambientPulse")

            root.layer?.addSublayer(borderLayer)
            window.contentView = root
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.8
                window.animator().alphaValue = 1
            }
            windows.append(window)
        }
    }

    private func hide() {
        let current = windows
        windows.removeAll()
        for window in current {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.45
                window.animator().alphaValue = 0
            }, completionHandler: {
                window.orderOut(nil)
            })
        }
    }
}

/// Graceful soft-landing banner + gentle dim veil during the wind-down buffer.
final class WindDownController: NSObject {
    var onAddOneMinute: (() -> Void)?
    var onRestNow: (() -> Void)?

    private var bannerWindow: NSPanel?
    private var veilWindows: [NSWindow] = []
    private var subtitleLabel: NSTextField?
    private var addOneButton: NSButton?

    func show(remainingSeconds: Int, totalSeconds: Int, canExtend: Bool) {
        if bannerWindow == nil {
            buildWindows()
        }
        update(remainingSeconds: remainingSeconds, totalSeconds: totalSeconds, canExtend: canExtend)
    }

    func update(remainingSeconds: Int, totalSeconds: Int, canExtend: Bool) {
        subtitleLabel?.stringValue = "Resting in \(remainingSeconds)s · pause typing 3s to enter now"
        addOneButton?.isEnabled = canExtend

        let progress = totalSeconds > 0
            ? min(1.0, max(0.0, Double(totalSeconds - remainingSeconds) / Double(totalSeconds)))
            : 1.0
        let targetAlpha = CGFloat(0.06 + progress * 0.34)
        for veil in veilWindows {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.85
                veil.animator().alphaValue = targetAlpha
            }
        }
    }

    func hide() {
        bannerWindow?.orderOut(nil)
        bannerWindow = nil
        subtitleLabel = nil
        addOneButton = nil

        let veils = veilWindows
        veilWindows.removeAll()
        for veil in veils {
            veil.orderOut(nil)
        }
    }

    private func buildWindows() {
        for screen in NSScreen.screens {
            let veil = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            veil.level = .floating
            veil.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            veil.backgroundColor = NSColor.black
            veil.isOpaque = false
            veil.hasShadow = false
            veil.ignoresMouseEvents = true
            veil.alphaValue = 0.04
            veil.orderFrontRegardless()
            veilWindows.append(veil)
        }

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 460
        let height: CGFloat = 58
        let frame = NSRect(
            x: screenFrame.midX - width / 2,
            y: screenFrame.maxY - height - 24,
            width: width,
            height: height
        )

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true

        let shell = NSVisualEffectView()
        shell.material = .hudWindow
        shell.blendingMode = .behindWindow
        shell.state = .active
        shell.wantsLayer = true
        shell.layer?.cornerRadius = 16
        shell.layer?.borderWidth = 1
        shell.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor

        let title = NSTextField(labelWithString: "Time to rest")
        title.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .white

        let sub = NSTextField(labelWithString: "")
        sub.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        sub.textColor = NSColor.white.withAlphaComponent(0.72)
        subtitleLabel = sub

        let textStack = NSStackView(views: [title, sub])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2

        let extendBtn = NSButton(title: "+1m", target: self, action: #selector(handleAddOne))
        extendBtn.bezelStyle = .rounded
        extendBtn.controlSize = .small
        addOneButton = extendBtn

        let restBtn = NSButton(title: "Rest now", target: self, action: #selector(handleRestNow))
        restBtn.bezelStyle = .rounded
        restBtn.controlSize = .small

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [textStack, spacer, extendBtn, restBtn])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false

        shell.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: shell.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: shell.trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: shell.centerYAnchor)
        ])

        panel.contentView = shell
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            panel.animator().alphaValue = 1
        }
        bannerWindow = panel
    }

    @objc private func handleAddOne() { onAddOneMinute?() }
    @objc private func handleRestNow() { onRestNow?() }
}

/// Calm, multi-screen frosted rest / pause sanctuary.
final class RestOverlayController: NSObject {
    var onReturnToWork: (() -> Void)?
    var onResumeFromPause: (() -> Void)?
    var onUndoManualRest: (() -> Void)?

    private var windows: [NSWindow] = []
    private var eyebrowLabel: NSTextField?
    private var timerLabel: NSTextField?
    private var promptLabel: NSTextField?
    private var lockHintLabel: NSTextField?
    private var primaryButton: NSButton?
    private var undoButton: NSButton?
    private var progressFillWidthConstraint: NSLayoutConstraint?
    private var currentIsPause = false
    private var primaryRevealed = false

    func show(snapshot: GuardianSnapshot, promptText: String) {
        hide(animated: false)
        currentIsPause = (snapshot.mode == .pause)
        primaryRevealed = currentIsPause

        let screens = NSScreen.screens
        let primaryScreen = NSScreen.main ?? screens.first

        for screen in screens {
            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false

            let backdrop = NSVisualEffectView(frame: NSRect(origin: .zero, size: screen.frame.size))
            backdrop.material = .fullScreenUI
            backdrop.blendingMode = .behindWindow
            backdrop.state = .active
            backdrop.wantsLayer = true

            // Subtle dark scrim for calm contrast
            let scrim = CALayer()
            scrim.frame = backdrop.bounds
            scrim.backgroundColor = NSColor.black.withAlphaComponent(0.56).cgColor
            backdrop.layer?.addSublayer(scrim)

            // Slow breathing ambient halo
            let haloSize = min(screen.frame.width, screen.frame.height) * 0.62
            let halo = CALayer()
            halo.bounds = CGRect(x: 0, y: 0, width: haloSize, height: haloSize)
            halo.position = CGPoint(x: backdrop.bounds.midX, y: backdrop.bounds.midY)
            halo.cornerRadius = haloSize / 2
            let tint = currentIsPause ? NSColor.systemYellow : NSColor.systemTeal
            halo.backgroundColor = tint.withAlphaComponent(0.08).cgColor

            let breath = CABasicAnimation(keyPath: "transform.scale")
            breath.fromValue = 0.92
            breath.toValue = 1.08
            breath.duration = 4.5
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            halo.add(breath, forKey: "breathingHalo")
            backdrop.layer?.addSublayer(halo)

            if screen == primaryScreen {
                attachPrimaryContent(to: backdrop, snapshot: snapshot, promptText: promptText)
            }

            window.contentView = backdrop
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.55
                window.animator().alphaValue = 1
            }
            windows.append(window)
        }

        NSApp.activate(ignoringOtherApps: true)
    }

    func update(snapshot: GuardianSnapshot, promptText: String) {
        if currentIsPause {
            timerLabel?.stringValue = formatClock(snapshot.remainingSeconds)
            let recoveredMin = snapshot.pauseRecoveredSeconds / 60
            if snapshot.remainingSeconds >= snapshot.maxWorkSeconds {
                promptLabel?.stringValue = "Focus budget fully recovered to \(snapshot.maxWorkSeconds / 60)m. Return whenever you're ready."
            } else if recoveredMin > 0 {
                promptLabel?.stringValue = "+\(recoveredMin)m recovered · 1 min paused restores 5 min of focus."
            } else {
                promptLabel?.stringValue = "Recovering gently · 1 min paused restores 5 min of focus."
            }
            return
        }

        timerLabel?.stringValue = formatClock(snapshot.restElapsedSeconds)
        promptLabel?.stringValue = promptText

        let ratio = snapshot.minimumRestSeconds > 0
            ? min(1.0, CGFloat(snapshot.restElapsedSeconds) / CGFloat(snapshot.minimumRestSeconds))
            : 1.0
        progressFillWidthConstraint?.constant = 220 * ratio

        let remainingLock = max(0, snapshot.minimumRestSeconds - snapshot.restElapsedSeconds)
        if remainingLock == 0 {
            lockHintLabel?.stringValue = "Rest as long as you like"
            if !primaryRevealed {
                primaryRevealed = true
                primaryButton?.isEnabled = true
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.6
                    primaryButton?.animator().alphaValue = 1
                }
            }
        } else {
            lockHintLabel?.stringValue = "Unlocks in \(formatClock(remainingLock))"
        }

        if snapshot.manualRestUndoSeconds > 0 {
            undoButton?.isHidden = false
            undoButton?.title = "Accidental tap? Return to work (\(snapshot.manualRestUndoSeconds)s)"
        } else {
            undoButton?.isHidden = true
        }
    }

    func hide(animated: Bool = true) {
        let current = windows
        windows.removeAll()
        eyebrowLabel = nil
        timerLabel = nil
        promptLabel = nil
        lockHintLabel = nil
        primaryButton = nil
        undoButton = nil
        progressFillWidthConstraint = nil

        for window in current {
            if animated {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.3
                    window.animator().alphaValue = 0
                }, completionHandler: {
                    window.orderOut(nil)
                })
            } else {
                window.orderOut(nil)
            }
        }
    }

    private func attachPrimaryContent(to parent: NSView, snapshot: GuardianSnapshot, promptText: String) {
        let eyebrow = NSTextField(labelWithString: currentIsPause ? "PAUSED" : "RESTING")
        eyebrow.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        eyebrow.textColor = (currentIsPause ? NSColor.systemYellow : NSColor.systemGreen).withAlphaComponent(0.85)
        eyebrow.alignment = .center
        eyebrowLabel = eyebrow

        let clock = NSTextField(labelWithString: formatClock(currentIsPause ? snapshot.remainingSeconds : snapshot.restElapsedSeconds))
        clock.font = NSFont.monospacedDigitSystemFont(ofSize: 72, weight: .light)
        clock.textColor = NSColor.white.withAlphaComponent(0.95)
        clock.alignment = .center
        timerLabel = clock

        let prompt = NSTextField(labelWithString: promptText)
        prompt.font = NSFont.systemFont(ofSize: 16, weight: .regular)
        prompt.textColor = NSColor.white.withAlphaComponent(0.76)
        prompt.alignment = .center
        prompt.maximumNumberOfLines = 2
        prompt.preferredMaxLayoutWidth = 420
        promptLabel = prompt

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(eyebrow)
        stack.addArrangedSubview(clock)
        stack.addArrangedSubview(prompt)

        if currentIsPause {
            let btn = NSButton(title: "Resume work", target: self, action: #selector(handleResume))
            btn.bezelStyle = .rounded
            btn.controlSize = .large
            btn.font = NSFont.systemFont(ofSize: 14, weight: .medium)
            primaryButton = btn
            stack.addArrangedSubview(btn)
        } else {
            let track = NSView()
            track.wantsLayer = true
            track.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
            track.layer?.cornerRadius = 1.5
            track.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                track.widthAnchor.constraint(equalToConstant: 220),
                track.heightAnchor.constraint(equalToConstant: 3)
            ])

            let fill = NSView()
            fill.wantsLayer = true
            fill.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.75).cgColor
            fill.layer?.cornerRadius = 1.5
            fill.translatesAutoresizingMaskIntoConstraints = false
            track.addSubview(fill)
            let fillWidth = fill.widthAnchor.constraint(equalToConstant: 0)
            progressFillWidthConstraint = fillWidth
            NSLayoutConstraint.activate([
                fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
                fill.topAnchor.constraint(equalTo: track.topAnchor),
                fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
                fillWidth
            ])

            let hint = NSTextField(labelWithString: "")
            hint.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            hint.textColor = NSColor.white.withAlphaComponent(0.46)
            hint.alignment = .center
            lockHintLabel = hint

            let btn = NSButton(title: "Back to work", target: self, action: #selector(handleReturn))
            btn.bezelStyle = .rounded
            btn.controlSize = .large
            btn.font = NSFont.systemFont(ofSize: 14, weight: .medium)
            btn.isEnabled = false
            btn.alphaValue = 0
            primaryButton = btn

            let undo = NSButton(title: "", target: self, action: #selector(handleUndo))
            undo.isBordered = false
            undo.font = NSFont.systemFont(ofSize: 12, weight: .regular)
            undo.contentTintColor = NSColor.white.withAlphaComponent(0.55)
            undo.isHidden = snapshot.manualRestUndoSeconds <= 0
            undoButton = undo

            stack.setCustomSpacing(24, after: prompt)
            stack.addArrangedSubview(track)
            stack.setCustomSpacing(8, after: track)
            stack.addArrangedSubview(hint)
            stack.addArrangedSubview(btn)
            stack.addArrangedSubview(undo)
        }

        parent.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
        ])

        update(snapshot: snapshot, promptText: promptText)
    }

    @objc private func handleReturn() { onReturnToWork?() }
    @objc private func handleResume() { onResumeFromPause?() }
    @objc private func handleUndo() { onUndoManualRest?() }
}

/// Minimal non-activating toast shown near the top-right corner.
final class ToastController {
    private var panel: NSPanel?
    private var hideTimer: Timer?

    func show(_ message: String, duration: TimeInterval = 4.0) {
        hideTimer?.invalidate()
        panel?.orderOut(nil)

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 330
        let height: CGFloat = 42
        let frame = NSRect(
            x: screenFrame.maxX - width - 16,
            y: screenFrame.maxY - height - 14,
            width: width,
            height: height
        )

        let toast = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        toast.level = .floating
        toast.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        toast.isFloatingPanel = true
        toast.hidesOnDeactivate = false
        toast.backgroundColor = .clear
        toast.isOpaque = false
        toast.hasShadow = true

        let shell = NSVisualEffectView()
        shell.material = .hudWindow
        shell.blendingMode = .behindWindow
        shell.state = .active
        shell.wantsLayer = true
        shell.layer?.cornerRadius = 12
        shell.layer?.borderWidth = 1
        shell.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor

        let label = NSTextField(labelWithString: message)
        label.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = NSColor.white.withAlphaComponent(0.92)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        shell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: shell.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: shell.trailingAnchor, constant: -14),
            label.centerYAnchor.constraint(equalTo: shell.centerYAnchor)
        ])

        toast.contentView = shell
        toast.alphaValue = 0
        toast.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            toast.animator().alphaValue = 1
        }
        panel = toast

        hideTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            guard let activePanel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                activePanel.animator().alphaValue = 0
            }, completionHandler: {
                activePanel.orderOut(nil)
            })
            self?.panel = nil
            self?.hideTimer = nil
        }
    }
}
