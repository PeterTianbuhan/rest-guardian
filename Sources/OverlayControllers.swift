import Cocoa
import QuartzCore

// The takeover is one continuous gesture, the way evening arrives:
//   level 0.0 – 0.4   last two minutes: warm low light seeps in from the screen edge
//   level 0.4 – 1.0   wind-down: the light drains towards the centre
//   rest              night, with the last glow on the horizon
// Nothing blinks, nothing uses an alert colour, and nothing takes the keyboard before rest begins.

/// How the screen looks at a given point of the takeover. Pure numbers, so the live overlay and
/// the still previews are drawn from the same source.
struct DuskLook {
    static let approachShare: CGFloat = 0.4

    /// Warm light around the edge of the screen, heaviest at the bottom.
    var rimLocations: [NSNumber]
    var rimColors: [CGColor]
    /// Night, coming down from the top.
    var shadeLocations: [NSNumber]
    var shadeColors: [CGColor]
    /// The glow on the horizon that the rest screen keeps.
    var horizonOpacity: Float

    init(level rawLevel: CGFloat) {
        let level = min(1, max(0, rawLevel))
        let approach = min(1, level / Self.approachShare)
        let windDown = max(0, (level - Self.approachShare) / (1 - Self.approachShare))
        func smooth(_ x: CGFloat) -> CGFloat {
            let t = min(1, max(0, x))
            return t * t * (3 - 2 * t)
        }

        // The light reaches further in, and gets fuller, as the session runs out;
        // once night starts to fall it gathers at the horizon instead.
        let reach = 1 - pow(1 - approach, 2)
        let rimInner = 0.94 - 0.44 * reach
        let rimPeak = 0.40 * smooth(approach) * (1 - smooth(windDown))
        let rimSteps = 6
        rimLocations = [0] + (0...rimSteps).map { step in
            let t = CGFloat(step) / CGFloat(rimSteps)
            return NSNumber(value: Double(rimInner + (1 - rimInner) * t))
        }
        rimColors = [Dusk.ember.withAlphaComponent(0).cgColor] + (0...rimSteps).map { step in
            let t = CGFloat(step) / CGFloat(rimSteps)
            return Dusk.ember.withAlphaComponent(rimPeak * t * t).cgColor
        }

        // Darkness is measured from the horizon outwards: the top of the screen goes first,
        // the place the light comes from goes last.
        let front = 1.0 - 1.35 * windDown
        let shadeSteps = 8
        shadeLocations = (0...shadeSteps).map { NSNumber(value: Double($0) / Double(shadeSteps)) }
        shadeColors = (0...shadeSteps).map { step in
            let t = CGFloat(step) / CGFloat(shadeSteps)
            return Dusk.ink.withAlphaComponent(0.76 * smooth((t - front) / 0.75)).cgColor
        }

        horizonOpacity = Float(0.3 * smooth((approach - 0.35) / 0.65) + 0.7 * smooth(windDown))
    }

    struct Layers {
        let shade: CAGradientLayer
        let horizon: CAGradientLayer
        let rim: CAGradientLayer

        func install(in host: CALayer) {
            host.addSublayer(shade)
            host.addSublayer(horizon)
            host.addSublayer(rim)
        }
    }

    static func makeLayers(in bounds: CGRect) -> Layers {
        // The rim's ellipse sits high, so the bottom edge warms first and the top last.
        let rim = CAGradientLayer()
        rim.type = .radial
        rim.frame = bounds
        rim.startPoint = CGPoint(x: 0.5, y: 0.6)
        rim.endPoint = CGPoint(x: 1.22, y: 1.4)

        // Same centre as the horizon glow, sized so the far top corners are the last stop.
        let shade = CAGradientLayer()
        shade.type = .radial
        shade.frame = bounds
        shade.startPoint = Dusk.horizonCenter
        shade.endPoint = CGPoint(x: Dusk.horizonCenter.x + 1.5, y: Dusk.horizonCenter.y + 1.42)

        return Layers(shade: shade, horizon: Dusk.makeHorizon(in: bounds), rim: rim)
    }

    func apply(to layers: Layers) {
        layers.rim.locations = rimLocations
        layers.rim.colors = rimColors
        layers.shade.locations = shadeLocations
        layers.shade.colors = shadeColors
        layers.horizon.opacity = horizonOpacity
    }
}

/// Click-through light over every screen for the approach and wind-down stages.
final class DuskController {
    private struct Surface {
        let window: NSWindow
        let layers: DuskLook.Layers
    }

    private var surfaces: [Surface] = []
    private var retireWork: DispatchWorkItem?

    var isVisible: Bool { !surfaces.isEmpty }

    /// Moves the light to `level`, gliding there over `duration` so one-second ticks read as continuous.
    func setLevel(_ level: CGFloat, duration: CFTimeInterval = 1.0) {
        retireWork?.cancel()
        retireWork = nil

        guard level > 0 else {
            fadeOut(duration: 0.6)
            return
        }

        if surfaces.count != NSScreen.screens.count {
            build()
            Dusk.withoutAnimation {
                let start = DuskLook(level: 0)
                surfaces.forEach { start.apply(to: $0.layers) }
            }
            CATransaction.flush()
        }
        let look = DuskLook(level: level)
        Dusk.animate(duration) {
            surfaces.forEach { look.apply(to: $0.layers) }
        }
    }

    /// Keeps the light in place while the rest screen fades in above it, then removes it.
    func retire(after delay: TimeInterval) {
        guard isVisible, retireWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.removeAll() }
        retireWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func build() {
        removeAll()
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            // Above the menu bar and the Dock, so the whole screen dims as one.
            window.level = .statusBar
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.isReleasedWhenClosed = false

            let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            root.wantsLayer = true
            let layers = DuskLook.makeLayers(in: root.bounds)
            if let host = root.layer { layers.install(in: host) }
            window.contentView = root
            window.orderFrontRegardless()
            surfaces.append(Surface(window: window, layers: layers))
        }
    }

    private func fadeOut(duration: TimeInterval) {
        let leaving = surfaces.map(\.window)
        surfaces.removeAll()
        for window in leaving {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = duration
                window.animator().alphaValue = 0
            }, completionHandler: {
                window.orderOut(nil)
            })
        }
    }

    private func removeAll() {
        retireWork?.cancel()
        retireWork = nil
        surfaces.forEach { $0.window.orderOut(nil) }
        surfaces.removeAll()
    }
}

/// Dark glass capsule shared by the wind-down pill and the toasts.
final class CapsuleChromeView: NSView {
    /// Still previews have no live blur behind them; draw the glass as a solid instead.
    var solid = false

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: bounds.height / 2,
            yRadius: bounds.height / 2
        )
        Dusk.ink.withAlphaComponent(solid ? 0.9 : 0.8).setFill()
        shape.fill()
        Dusk.cream.withAlphaComponent(0.13).setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

enum CapsulePanel {
    static func make(frame: NSRect, content: NSView) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false

        let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.appearance = NSAppearance(named: .darkAqua)
        glass.maskImage = Dusk.capsuleMask(height: frame.height)

        let chrome = CapsuleChromeView(frame: glass.bounds)
        chrome.autoresizingMask = [.width, .height]
        glass.addSubview(chrome)

        content.frame = glass.bounds
        content.autoresizingMask = [.width, .height]
        glass.addSubview(content)

        panel.contentView = glass
        return panel
    }

    /// Fades the panel in while it settles a few points into place.
    static func present(_ panel: NSPanel, from offset: CGFloat = 8) {
        let target = panel.frame
        panel.setFrame(target.offsetBy(dx: 0, dy: offset), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.45
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        }
    }

    static func dismiss(_ panel: NSPanel) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }
}

/// The one thing with words during wind-down: a small capsule under the menu bar.
final class WindDownPillView: NSView {
    static let size = NSSize(width: 436, height: 46)

    let message = NSTextField(labelWithString: "")
    let extendButton: QuietButton
    let restButton: QuietButton

    init(target: AnyObject?, extend: Selector?, rest: Selector?) {
        extendButton = QuietButton("+1 min", tone: .onInk, target: target, action: extend)
        restButton = QuietButton("Rest now", tone: .onInk, target: target, action: rest)
        super.init(frame: NSRect(origin: .zero, size: Self.size))

        message.translatesAutoresizingMaskIntoConstraints = false
        message.lineBreakMode = .byTruncatingTail
        addSubview(message)
        addSubview(extendButton)
        addSubview(restButton)

        NSLayoutConstraint.activate([
            message.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            message.centerYAnchor.constraint(equalTo: centerYAnchor),
            restButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            restButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            extendButton.trailingAnchor.constraint(equalTo: restButton.leadingAnchor, constant: -6),
            extendButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            message.trailingAnchor.constraint(lessThanOrEqualTo: extendButton.leadingAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { nil }

    func update(remainingSeconds: Int, canExtend: Bool) {
        let text = NSMutableAttributedString(
            string: "Finish your thought",
            attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: Dusk.cream.withAlphaComponent(0.95)
            ]
        )
        text.append(NSAttributedString(
            string: "   rest in \(remainingSeconds)s",
            attributes: [
                .font: Dusk.digits(13, .regular),
                .foregroundColor: Dusk.cream.withAlphaComponent(0.52)
            ]
        ))
        message.attributedStringValue = text
        extendButton.isEnabled = canExtend
    }
}

final class WindDownController: NSObject {
    var onAddOneMinute: (() -> Void)?
    var onRestNow: (() -> Void)?

    private var panel: NSPanel?
    private var pill: WindDownPillView?

    func show(remainingSeconds: Int, canExtend: Bool) {
        if panel == nil {
            let view = WindDownPillView(target: self, extend: #selector(handleAddOne), rest: #selector(handleRestNow))
            let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            let size = WindDownPillView.size
            let frame = NSRect(x: area.midX - size.width / 2, y: area.maxY - size.height - 14, width: size.width, height: size.height)
            let made = CapsulePanel.make(frame: frame, content: view)
            pill = view
            panel = made
            view.update(remainingSeconds: remainingSeconds, canExtend: canExtend)
            CapsulePanel.present(made)
            return
        }
        update(remainingSeconds: remainingSeconds, canExtend: canExtend)
    }

    func update(remainingSeconds: Int, canExtend: Bool) {
        pill?.update(remainingSeconds: remainingSeconds, canExtend: canExtend)
    }

    func hide() {
        guard let leaving = panel else { return }
        panel = nil
        pill = nil
        CapsulePanel.dismiss(leaving)
    }

    @objc private func handleAddOne() { onAddOneMinute?() }
    @objc private func handleRestNow() { onRestNow?() }
}

/// Night: ink over the softened desktop, with the last light low on the horizon.
final class RestBackdropView: NSView {
    private let tint = CALayer()
    private let horizon: CAGradientLayer

    /// `still` replaces the live blur with a given picture (previews only).
    init(frame: NSRect, still: NSImage? = nil) {
        horizon = Dusk.makeHorizon(in: NSRect(origin: .zero, size: frame.size))
        super.init(frame: frame)
        wantsLayer = true

        if let still {
            let picture = NSImageView(frame: bounds)
            picture.image = still
            picture.imageScaling = .scaleAxesIndependently
            picture.autoresizingMask = [.width, .height]
            addSubview(picture)
        } else {
            let blur = NSVisualEffectView(frame: bounds)
            blur.material = .fullScreenUI
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.appearance = NSAppearance(named: .darkAqua)
            blur.autoresizingMask = [.width, .height]
            addSubview(blur)
        }

        let lightHost = NSView(frame: bounds)
        lightHost.wantsLayer = true
        lightHost.autoresizingMask = [.width, .height]
        addSubview(lightHost)

        tint.frame = bounds
        tint.backgroundColor = Dusk.ink.withAlphaComponent(0.76).cgColor
        lightHost.layer?.addSublayer(tint)
        lightHost.layer?.addSublayer(horizon)

        // A little grain keeps the long gradients from banding and gives the dark some tooth.
        let grain = CALayer()
        grain.frame = bounds
        grain.backgroundColor = NSColor(patternImage: Dusk.grain).cgColor
        grain.opacity = 0.05
        lightHost.layer?.addSublayer(grain)
    }

    required init?(coder: NSCoder) { nil }

    /// Ten-second cycle: five in, five out. Slow enough to breathe along with, too slow to pull the eye.
    func startBreathing() {
        let breath = CABasicAnimation(keyPath: "opacity")
        breath.fromValue = 1.0
        breath.toValue = 0.68
        breath.duration = 5
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        horizon.add(breath, forKey: "breath")
    }
}

/// Clock, one line, and the way back. Used on the main screen only.
final class RestContentView: NSView {
    static let trackWidth: CGFloat = 168

    let clock = NSTextField(labelWithString: "")
    let prompt = NSTextField(labelWithString: "")
    private let track = NSView()
    private let fill = CALayer()
    private let caption = NSTextField(labelWithString: "")
    private let lockGroup = NSView()
    let primaryButton: QuietButton
    let undoButton: QuietButton

    private let isPause: Bool
    private var unlocked = false

    init(isPause: Bool, target: AnyObject?, primary: Selector?, undo: Selector?) {
        self.isPause = isPause
        primaryButton = QuietButton(isPause ? "Resume" : "Back to work", tone: .onInk, height: 40, target: target, action: primary)
        undoButton = QuietButton("", tone: .onInk, height: 26, target: target, action: undo)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        clock.font = Dusk.digits(116, .thin)
        clock.textColor = Dusk.cream.withAlphaComponent(0.94)
        clock.alignment = .center

        prompt.font = NSFont.systemFont(ofSize: 17, weight: .regular)
        prompt.textColor = Dusk.cream.withAlphaComponent(0.62)
        prompt.alignment = .center
        prompt.maximumNumberOfLines = 2
        prompt.preferredMaxLayoutWidth = 460
        prompt.wantsLayer = true

        track.wantsLayer = true
        track.layer?.backgroundColor = Dusk.cream.withAlphaComponent(0.14).cgColor
        track.layer?.cornerRadius = 1
        fill.backgroundColor = Dusk.cream.withAlphaComponent(0.78).cgColor
        fill.cornerRadius = 1
        fill.frame = CGRect(x: 0, y: 0, width: 0, height: 2)
        track.layer?.addSublayer(fill)

        caption.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        caption.textColor = Dusk.cream.withAlphaComponent(0.36)
        caption.alignment = .center

        for view in [clock, prompt, lockGroup, primaryButton, undoButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        for view in [track, caption] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            lockGroup.addSubview(view)
        }

        // The slot under the prompt has a fixed height: the bar and the button trade places
        // without the clock moving.
        NSLayoutConstraint.activate([
            clock.topAnchor.constraint(equalTo: topAnchor),
            clock.centerXAnchor.constraint(equalTo: centerXAnchor),
            leadingAnchor.constraint(lessThanOrEqualTo: clock.leadingAnchor),
            trailingAnchor.constraint(greaterThanOrEqualTo: clock.trailingAnchor),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 480),

            prompt.topAnchor.constraint(equalTo: clock.bottomAnchor, constant: 6),
            prompt.centerXAnchor.constraint(equalTo: centerXAnchor),

            lockGroup.topAnchor.constraint(equalTo: prompt.bottomAnchor, constant: 52),
            lockGroup.centerXAnchor.constraint(equalTo: centerXAnchor),
            lockGroup.widthAnchor.constraint(equalToConstant: 280),
            lockGroup.heightAnchor.constraint(equalToConstant: 40),

            track.topAnchor.constraint(equalTo: lockGroup.topAnchor, constant: 8),
            track.centerXAnchor.constraint(equalTo: lockGroup.centerXAnchor),
            track.widthAnchor.constraint(equalToConstant: Self.trackWidth),
            track.heightAnchor.constraint(equalToConstant: 2),
            caption.topAnchor.constraint(equalTo: track.bottomAnchor, constant: 12),
            caption.centerXAnchor.constraint(equalTo: lockGroup.centerXAnchor),

            primaryButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            primaryButton.centerYAnchor.constraint(equalTo: lockGroup.centerYAnchor),

            undoButton.topAnchor.constraint(equalTo: lockGroup.bottomAnchor, constant: 28),
            undoButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            undoButton.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        lockGroup.isHidden = isPause
        primaryButton.alphaValue = isPause ? 1 : 0
        primaryButton.isEnabled = isPause
        undoButton.isHidden = true
        unlocked = isPause
    }

    required init?(coder: NSCoder) { nil }

    func apply(snapshot: GuardianSnapshot, promptText: String, animated: Bool) {
        if isPause {
            clock.stringValue = formatClock(snapshot.remainingSeconds)
            let recoveredMinutes = snapshot.pauseRecoveredSeconds / 60
            if snapshot.remainingSeconds >= snapshot.maxWorkSeconds {
                setPrompt("Fully recharged. Come back whenever you like.", animated: animated)
            } else if recoveredMinutes > 0 {
                setPrompt("Paused · \(recoveredMinutes) min of focus back so far", animated: animated)
            } else {
                setPrompt("Paused · every minute away gives five back", animated: animated)
            }
            return
        }

        clock.stringValue = formatClock(snapshot.restElapsedSeconds)
        setPrompt(promptText, animated: animated)

        let ratio = snapshot.minimumRestSeconds > 0
            ? min(1, CGFloat(snapshot.restElapsedSeconds) / CGFloat(snapshot.minimumRestSeconds))
            : 1
        let fillFrame = CGRect(x: 0, y: 0, width: Self.trackWidth * ratio, height: 2)
        if animated {
            Dusk.animate(1.0) { fill.frame = fillFrame }
        } else {
            Dusk.withoutAnimation { fill.frame = fillFrame }
        }

        let remainingLock = max(0, snapshot.minimumRestSeconds - snapshot.restElapsedSeconds)
        if remainingLock == 0 {
            unlock(animated: animated)
        } else if remainingLock <= 60 {
            caption.stringValue = "Unlocks in under a minute"
        } else {
            caption.stringValue = "Unlocks in \(Int((Double(remainingLock) / 60).rounded(.up))) min"
        }

        if snapshot.manualRestUndoSeconds > 0 {
            undoButton.title = "Tapped by mistake? Undo · \(snapshot.manualRestUndoSeconds)"
            undoButton.isHidden = false
        } else {
            undoButton.isHidden = true
        }
    }

    private func setPrompt(_ text: String, animated: Bool) {
        guard prompt.stringValue != text else { return }
        if animated, !prompt.stringValue.isEmpty {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.9
            prompt.layer?.add(fade, forKey: "promptFade")
        }
        prompt.stringValue = text
    }

    private func unlock(animated: Bool) {
        guard !unlocked else { return }
        unlocked = true
        primaryButton.isEnabled = true
        guard animated else {
            lockGroup.alphaValue = 0
            primaryButton.alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.9
            lockGroup.animator().alphaValue = 0
            primaryButton.animator().alphaValue = 1
        }
    }
}

final class RestOverlayController: NSObject {
    var onReturnToWork: (() -> Void)?
    var onResumeFromPause: (() -> Void)?
    var onUndoManualRest: (() -> Void)?

    private var windows: [NSWindow] = []
    private var content: RestContentView?
    private var currentIsPause = false

    func show(snapshot: GuardianSnapshot, promptText: String) {
        hide(animated: false)
        currentIsPause = (snapshot.mode == .pause)

        let screens = NSScreen.screens
        let mainScreen = NSScreen.main ?? screens.first

        for screen in screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.isReleasedWhenClosed = false

            let backdrop = RestBackdropView(frame: NSRect(origin: .zero, size: screen.frame.size))
            if screen == mainScreen {
                let view = RestContentView(
                    isPause: currentIsPause,
                    target: self,
                    primary: currentIsPause ? #selector(handleResume) : #selector(handleReturn),
                    undo: #selector(handleUndo)
                )
                backdrop.addSubview(view)
                NSLayoutConstraint.activate([
                    view.centerXAnchor.constraint(equalTo: backdrop.centerXAnchor),
                    view.centerYAnchor.constraint(equalTo: backdrop.centerYAnchor, constant: -8)
                ])
                view.apply(snapshot: snapshot, promptText: promptText, animated: false)
                content = view
            }
            backdrop.startBreathing()

            window.contentView = backdrop
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.9
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                window.animator().alphaValue = 1
            }
            windows.append(window)
        }

        NSApp.activate(ignoringOtherApps: true)
    }

    func update(snapshot: GuardianSnapshot, promptText: String) {
        content?.apply(snapshot: snapshot, promptText: promptText, animated: true)
    }

    func hide(animated: Bool = true) {
        let leaving = windows
        windows.removeAll()
        content = nil

        for window in leaving {
            if animated {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.6
                    window.animator().alphaValue = 0
                }, completionHandler: {
                    window.orderOut(nil)
                })
            } else {
                window.orderOut(nil)
            }
        }
    }

    @objc private func handleReturn() { onReturnToWork?() }
    @objc private func handleResume() { onResumeFromPause?() }
    @objc private func handleUndo() { onUndoManualRest?() }
}

/// A short line that appears under the menu bar and leaves on its own.
final class ToastController {
    private var panel: NSPanel?
    private var hideTimer: Timer?

    func show(_ message: String, duration: TimeInterval = 4.0) {
        hideTimer?.invalidate()
        panel?.orderOut(nil)

        let label = NSTextField(labelWithString: message)
        label.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = Dusk.cream.withAlphaComponent(0.92)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail

        let area = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let height: CGFloat = 36
        let width = min(area.width - 32, ceil(label.intrinsicContentSize.width) + 40)
        let frame = NSRect(x: area.maxX - width - 14, y: area.maxY - height - 12, width: width, height: height)

        let holder = NSView(frame: NSRect(origin: .zero, size: frame.size))
        label.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -18),
            label.centerYAnchor.constraint(equalTo: holder.centerYAnchor)
        ])

        let toast = CapsulePanel.make(frame: frame, content: holder)
        toast.ignoresMouseEvents = true
        CapsulePanel.present(toast, from: 6)
        panel = toast

        hideTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            guard let self, let active = self.panel else { return }
            self.panel = nil
            self.hideTimer = nil
            CapsulePanel.dismiss(active)
        }
    }
}
