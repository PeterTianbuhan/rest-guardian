import Cocoa
import QuartzCore

/// One light, three colours. Everything the app puts on screen is made of these.
enum Dusk {
    /// Warm near-black: the night the screen settles into.
    static let ink = NSColor(srgbRed: 0.071, green: 0.059, blue: 0.055, alpha: 1)
    /// Paper white for text on ink.
    static let cream = NSColor(srgbRed: 0.961, green: 0.929, blue: 0.882, alpha: 1)
    /// Low-sun light. The only accent.
    static let ember = NSColor(srgbRed: 0.965, green: 0.612, blue: 0.365, alpha: 1)

    /// Where the light comes from: just below the bottom edge, as if the sun had only now gone under.
    static let horizonCenter = CGPoint(x: 0.5, y: -0.28)

    /// The glow on the horizon. Wind-down fades it in; the rest screen keeps it.
    static func makeHorizon(in bounds: CGRect) -> CAGradientLayer {
        let layer = CAGradientLayer()
        layer.type = .radial
        layer.frame = bounds
        layer.startPoint = horizonCenter
        layer.endPoint = CGPoint(x: horizonCenter.x + 1.18, y: horizonCenter.y + 0.98)
        layer.locations = [0, 0.29, 0.44, 0.62, 0.82, 1]
        layer.colors = [0.82, 0.64, 0.39, 0.17, 0.05, 0].map { ember.withAlphaComponent($0).cgColor }
        return layer
    }

    /// Fine monochrome noise, tiled.
    static let grain: NSImage = {
        let side = 160
        var seed: UInt64 = 0x9E3779B97F4A7C15
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for index in 0..<(side * side) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let value = UInt8(truncatingIfNeeded: seed >> 40)
            let alpha = UInt8(truncatingIfNeeded: seed >> 52)
            let premultiplied = UInt8((UInt16(value) * UInt16(alpha)) / 255)
            pixels[index * 4] = premultiplied
            pixels[index * 4 + 1] = premultiplied
            pixels[index * 4 + 2] = premultiplied
            pixels[index * 4 + 3] = alpha
        }
        let context = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return NSImage(cgImage: context.makeImage()!, size: NSSize(width: side / 2, height: side / 2))
    }()

    static func digits(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    /// Stretchable capsule mask so a blurred panel is truly round, not a square with rounded paint.
    static func capsuleMask(height: CGFloat) -> NSImage {
        let radius = height / 2
        let size = NSSize(width: height + 1, height: height)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: 0, left: radius, bottom: 0, right: radius)
        image.resizingMode = .stretch
        return image
    }

    static func withoutAnimation(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    static func animate(_ duration: CFTimeInterval, _ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        body()
        CATransaction.commit()
    }
}

/// A capsule button that sits quietly until the pointer reaches it.
final class QuietButton: NSButton {
    enum Tone {
        /// Cream on the dark overlays.
        case onInk
        /// Follows the system appearance (menu bar popover).
        case adaptive
        /// Words only, for the things you rarely need.
        case plain
    }

    private let tone: Tone
    private let height: CGFloat
    private var hovering = false
    private var hoverArea: NSTrackingArea?

    init(_ title: String, tone: Tone, height: CGFloat = 28, target: AnyObject?, action: Selector?) {
        self.tone = tone
        self.height = height
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        setButtonType(.momentaryChange)
        font = tone == .plain
            ? NSFont.systemFont(ofSize: 12, weight: .regular)
            : NSFont.systemFont(ofSize: height >= 36 ? 14 : 12.5, weight: .medium)
        focusRingType = .none
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) { nil }

    override var title: String {
        didSet { invalidateIntrinsicContentSize(); needsDisplay = true }
    }

    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    private var titleAttributes: [NSAttributedString.Key: Any] {
        [.font: font ?? NSFont.systemFont(ofSize: 12.5, weight: .medium)]
    }

    override var intrinsicContentSize: NSSize {
        let textWidth = ceil((title as NSString).size(withAttributes: titleAttributes).width)
        return NSSize(width: textWidth + (tone == .plain ? 0 : height * 0.9), height: height)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let base: NSColor = (tone == .onInk) ? Dusk.cream : NSColor.labelColor
        let fillAlpha: CGFloat
        let textAlpha: CGFloat
        if tone == .plain {
            fillAlpha = 0; textAlpha = isHighlighted ? 1 : (hovering ? 0.85 : 0.5)
        } else if !isEnabled {
            fillAlpha = 0.04; textAlpha = 0.28
        } else if isHighlighted {
            fillAlpha = 0.26; textAlpha = 1
        } else if hovering {
            fillAlpha = 0.17; textAlpha = 1
        } else {
            fillAlpha = (tone == .onInk) ? 0.11 : 0.07; textAlpha = 0.88
        }

        base.withAlphaComponent(fillAlpha).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()

        var attributes = titleAttributes
        attributes[.foregroundColor] = base.withAlphaComponent(textAlpha)
        let text = title as NSString
        let size = text.size(withAttributes: attributes)
        let origin = NSPoint(
            x: (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2 + (isFlipped ? -0.5 : 0.5)
        )
        text.draw(at: origin, withAttributes: attributes)
    }
}

/// Menu bar glyph: a ring that empties as the session runs out. One shape for every state.
enum StatusGlyph {
    enum Kind {
        case ring(remaining: CGFloat)
        case pause
        case moon
        case waiting
    }

    static func image(_ kind: Kind, tint: NSColor?) -> NSImage {
        if case .moon = kind, let moon = NSImage(systemSymbolName: "moon.fill", accessibilityDescription: "Resting") {
            let configured = moon.withSymbolConfiguration(.init(pointSize: 11.5, weight: .medium)) ?? moon
            configured.isTemplate = true
            return configured
        }

        let image = NSImage(size: NSSize(width: 15, height: 15), flipped: false) { rect in
            let ink = tint ?? NSColor.black
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius: CGFloat = 5.4

            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = 1.6
            ink.withAlphaComponent(0.28).setStroke()
            if case .waiting = kind {
                track.setLineDash([2.2, 2.4], count: 2, phase: 0)
                ink.withAlphaComponent(0.7).setStroke()
            }
            track.stroke()

            switch kind {
            case .ring(let remaining):
                let fraction = min(1, max(0, remaining))
                guard fraction > 0.004 else { break }
                let arc = NSBezierPath()
                arc.appendArc(
                    withCenter: center,
                    radius: radius,
                    startAngle: 90,
                    endAngle: 90 - 360 * fraction,
                    clockwise: true
                )
                arc.lineWidth = 1.6
                arc.lineCapStyle = .round
                ink.setStroke()
                arc.stroke()
            case .pause:
                ink.setFill()
                NSBezierPath(roundedRect: NSRect(x: center.x - 2.6, y: center.y - 2.6, width: 1.7, height: 5.2), xRadius: 0.6, yRadius: 0.6).fill()
                NSBezierPath(roundedRect: NSRect(x: center.x + 0.9, y: center.y - 2.6, width: 1.7, height: 5.2), xRadius: 0.6, yRadius: 0.6).fill()
            case .moon, .waiting:
                break
            }
            return true
        }
        image.isTemplate = (tint == nil)
        return image
    }
}
