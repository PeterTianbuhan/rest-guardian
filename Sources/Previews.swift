import Cocoa
import CoreImage
import QuartzCore

/// `--render-previews <dir>` writes stills of every stage without putting anything on screen.
/// The live blur cannot be drawn offscreen, so a softened stand-in desktop takes its place.
enum Previews {
    static let canvas = NSSize(width: 1470, height: 956)
    static let scale: CGFloat = 2

    static func renderAll(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        for (name, dark) in [("light", false), ("dark", true)] {
            let desk = desktop(dark: dark)
            write(stage(desk, level: 0.14), "1-approach-early-\(name)", directory)
            write(stage(desk, level: 0.40), "2-approach-late-\(name)", directory)
            write(stage(desk, level: 0.70, pillSeconds: 8), "3-winddown-mid-\(name)", directory)
            write(stage(desk, level: 1.00, pillSeconds: 1), "4-winddown-end-\(name)", directory)
            write(rest(desk, mode: .rest, elapsed: 97, minimum: 300), "5-rest-\(name)", directory)
            write(rest(desk, mode: .rest, elapsed: 431, minimum: 300), "6-rest-unlocked-\(name)", directory)
        }
        write(rest(desktop(dark: true), mode: .rest, elapsed: 3, minimum: 300, undo: 7), "7-rest-undo-dark", directory)
        write(rest(desktop(dark: true), mode: .pause, elapsed: 0, minimum: 300), "8-pause-dark", directory)
        write(glyphSheet(), "9-menubar-glyphs", directory)
        write(popoverSheet(), "10-popover", directory)
    }

    // MARK: stages

    private static func stage(_ desk: CGImage, level: CGFloat, pillSeconds: Int? = nil) -> CGImage {
        draw { context in
            let bounds = CGRect(origin: .zero, size: canvas)
            context.draw(desk, in: bounds)

            let layers = DuskLook.makeLayers(in: bounds)
            DuskLook(level: level).apply(to: layers)
            let host = CALayer()
            host.frame = bounds
            layers.install(in: host)
            host.render(in: context)

            if let pillSeconds {
                let pill = WindDownPillView(target: nil, extend: nil, rest: nil)
                pill.update(remainingSeconds: pillSeconds, canExtend: true)
                let size = WindDownPillView.size
                let holder = NSView(frame: NSRect(origin: .zero, size: size))
                let chrome = CapsuleChromeView(frame: holder.bounds)
                chrome.solid = true
                holder.addSubview(chrome)
                pill.frame = holder.bounds
                holder.addSubview(pill)
                paint(holder, at: CGPoint(x: (canvas.width - size.width) / 2, y: canvas.height - 25 - size.height - 14), in: context)
            }
        }
    }

    private static func rest(_ desk: CGImage, mode: GuardianMode, elapsed: Int, minimum: Int, undo: Int = 0) -> CGImage {
        let softened = soften(desk)
        let still = NSImage(cgImage: softened, size: canvas)
        let backdrop = RestBackdropView(frame: NSRect(origin: .zero, size: canvas), still: still)

        let snapshot = GuardianSnapshot(
            mode: mode,
            remainingSeconds: mode == .pause ? 1284 : 0,
            continuousWorkSeconds: 0,
            maxWorkSeconds: 3000,
            restElapsedSeconds: elapsed,
            minimumRestSeconds: minimum,
            windDownRemainingSeconds: 0,
            pauseRecoveredSeconds: mode == .pause ? 180 : 0,
            workExtensionHeadroomSeconds: 0,
            manualRestUndoSeconds: undo,
            deferralReason: nil,
            isIdleRecovering: false,
            idleRecoveredSessionSeconds: 0,
            isApproachingRest: false,
            sessionSeconds: 1500
        )
        let content = RestContentView(isPause: mode == .pause, target: nil, primary: nil, undo: nil)
        backdrop.addSubview(content)
        NSLayoutConstraint.activate([
            content.centerXAnchor.constraint(equalTo: backdrop.centerXAnchor),
            content.centerYAnchor.constraint(equalTo: backdrop.centerYAnchor, constant: -8)
        ])
        content.apply(snapshot: snapshot, promptText: GuardianCopy.restPrompts[0], animated: false)

        return draw { context in
            paint(backdrop, at: .zero, in: context)
        }
    }

    private static func popoverSheet() -> CGImage {
        func snapshot(_ mode: GuardianMode, remaining: Int, approaching: Bool = false) -> GuardianSnapshot {
            GuardianSnapshot(
                mode: mode,
                remainingSeconds: remaining,
                continuousWorkSeconds: mode == .rest ? 0 : (approaching ? 1410 : 672),
                maxWorkSeconds: 3000,
                restElapsedSeconds: 192,
                minimumRestSeconds: 300,
                windDownRemainingSeconds: 9,
                pauseRecoveredSeconds: 0,
                workExtensionHeadroomSeconds: 600,
                manualRestUndoSeconds: 0,
                deferralReason: nil,
                isIdleRecovering: false,
                idleRecoveredSessionSeconds: 0,
                isApproachingRest: approaching,
                sessionSeconds: 1500
            )
        }
        let states: [(GuardianSnapshot, Bool)] = [
            (snapshot(.work, remaining: 828), false),
            (snapshot(.work, remaining: 92, approaching: true), false),
            (snapshot(.work, remaining: 828), true),
            (snapshot(.work, remaining: 92, approaching: true), true),
            (snapshot(.windingDown, remaining: 0, approaching: false), true)
        ]
        let cell = MenuPopoverViewController.size
        let size = NSSize(width: (cell.width + 24) * CGFloat(states.count) + 24, height: cell.height + 48)
        return draw(size: size, scale: 2) { context in
            context.setFillColor(NSColor(white: 0.5, alpha: 1).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            for (index, state) in states.enumerated() {
                let dark = state.1
                let origin = CGPoint(x: 24 + CGFloat(index) * (cell.width + 24), y: 24)
                let plate = CGRect(origin: origin, size: cell)
                context.addPath(CGPath(roundedRect: plate, cornerWidth: 12, cornerHeight: 12, transform: nil))
                context.setFillColor((dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.95, alpha: 1)).cgColor)
                context.fillPath()

                let controller = MenuPopoverViewController()
                let view = controller.view
                view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                controller.update(snapshot: state.0)
                paint(view, at: origin, in: context, appearance: dark ? .darkAqua : .aqua)
            }
        }
    }

    private static func glyphSheet() -> CGImage {
        let kinds: [(StatusGlyph.Kind, NSColor?, String)] = [
            (.ring(remaining: 1.0), nil, " 25:00"),
            (.ring(remaining: 0.55), nil, " 13:48"),
            (.ring(remaining: 0.06), Dusk.ember, " 01:32"),
            (.ring(remaining: 0), Dusk.ember, " 9s"),
            (.moon, nil, " 03:12"),
            (.pause, nil, " 21:24"),
            (.waiting, nil, " Later")
        ]
        let size = NSSize(width: 640, height: 60)
        return draw(size: size, scale: 4) { context in
            for (row, dark) in [(0, false), (1, true)] {
                let band = CGRect(x: 0, y: CGFloat(row) * 30, width: size.width, height: 30)
                context.setFillColor((dark ? NSColor(white: 0.14, alpha: 1) : NSColor(white: 0.93, alpha: 1)).cgColor)
                context.fill(band)
                var x: CGFloat = 16
                for (kind, tint, text) in kinds {
                    let ink = tint ?? (dark ? NSColor.white : NSColor.black)
                    let image = StatusGlyph.image(kind, tint: ink)
                    let graphics = NSGraphicsContext(cgContext: context, flipped: false)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = graphics
                    if case .moon = kind {
                        let tinted = NSImage(size: image.size, flipped: false) { rect in
                            image.draw(in: rect)
                            ink.set()
                            rect.fill(using: .sourceAtop)
                            return true
                        }
                        tinted.draw(in: NSRect(x: x, y: band.minY + 8, width: image.size.width, height: image.size.height))
                    } else {
                        image.draw(in: NSRect(x: x, y: band.minY + 7.5, width: 15, height: 15))
                    }
                    (text as NSString).draw(
                        at: NSPoint(x: x + 16, y: band.minY + 7.5),
                        withAttributes: [.font: Dusk.digits(12, .medium), .foregroundColor: ink]
                    )
                    NSGraphicsContext.restoreGraphicsState()
                    x += 88
                }
            }
        }
    }

    // MARK: stand-in desktop

    /// A plausible working screen: a wallpaper, one large document or editor window, a menu bar.
    private static func desktop(dark: Bool) -> CGImage {
        draw { context in
            let bounds = CGRect(origin: .zero, size: canvas)
            let wallpaper = dark
                ? [NSColor(srgbRed: 0.10, green: 0.11, blue: 0.16, alpha: 1), NSColor(srgbRed: 0.16, green: 0.13, blue: 0.22, alpha: 1)]
                : [NSColor(srgbRed: 0.60, green: 0.72, blue: 0.86, alpha: 1), NSColor(srgbRed: 0.84, green: 0.80, blue: 0.88, alpha: 1)]
            let gradient = CGGradient(colorsSpace: nil, colors: wallpaper.map(\.cgColor) as CFArray, locations: [0, 1])!
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: canvas.width, y: canvas.height), options: [])

            let menuBar = CGRect(x: 0, y: canvas.height - 25, width: canvas.width, height: 25)
            context.setFillColor((dark ? NSColor(white: 0.10, alpha: 0.9) : NSColor(white: 0.97, alpha: 0.9)).cgColor)
            context.fill(menuBar)

            let window = bounds.insetBy(dx: 70, dy: 46).offsetBy(dx: 0, dy: -8)
            let paper = dark ? NSColor(white: 0.115, alpha: 1) : NSColor.white
            let line = dark ? NSColor(white: 1, alpha: 0.20) : NSColor(white: 0, alpha: 0.16)
            let chrome = dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.955, alpha: 1)

            context.setShadow(offset: CGSize(width: 0, height: -12), blur: 40, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            context.addPath(CGPath(roundedRect: window, cornerWidth: 12, cornerHeight: 12, transform: nil))
            context.setFillColor(paper.cgColor)
            context.fillPath()
            context.setShadow(offset: .zero, blur: 0, color: nil)

            context.saveGState()
            context.addPath(CGPath(roundedRect: window, cornerWidth: 12, cornerHeight: 12, transform: nil))
            context.clip()
            context.setFillColor(chrome.cgColor)
            context.fill(CGRect(x: window.minX, y: window.maxY - 40, width: window.width, height: 40))
            context.fill(CGRect(x: window.minX, y: window.minY, width: 220, height: window.height - 40))
            context.restoreGState()

            var seed: UInt64 = 42
            func next() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat((seed >> 33) % 1000) / 1000
            }
            context.setFillColor(line.cgColor)
            var y = window.maxY - 76
            while y > window.minY + 30 {
                let indent = CGFloat(Int(next() * 3)) * 26
                let width = 160 + next() * 620
                if next() > 0.14 {
                    context.fill(CGRect(x: window.minX + 256 + indent, y: y, width: width, height: 7))
                }
                y -= 22
            }
            y = window.maxY - 76
            while y > window.minY + 30 {
                context.fill(CGRect(x: window.minX + 22, y: y, width: 70 + next() * 100, height: 7))
                y -= 26
            }
        }
    }

    /// Approximates what the system's dark full-screen blur does to the desktop behind it.
    private static func soften(_ image: CGImage) -> CGImage {
        let input = CIImage(cgImage: image)
        let blurred = input.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 64])
            .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.12, kCIInputSaturationKey: 1.15])
            .cropped(to: input.extent)
        let dimmed = CIImage(color: CIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 0.5))
            .cropped(to: input.extent)
            .composited(over: blurred)
        return CIContext().createCGImage(dimmed, from: input.extent) ?? image
    }

    // MARK: plumbing

    private static func draw(size: NSSize = canvas, scale: CGFloat = scale, _ body: (CGContext) -> Void) -> CGImage {
        let context = CGContext(
            data: nil,
            width: Int(size.width * scale),
            height: Int(size.height * scale),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.scaleBy(x: scale, y: scale)
        body(context)
        return context.makeImage()!
    }

    /// Lays a view out in an offscreen window and draws it, layers included.
    private static func paint(_ view: NSView, at origin: CGPoint, in context: CGContext, appearance: NSAppearance.Name = .darkAqua) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: view.frame.size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let host = NSView(frame: NSRect(origin: .zero, size: view.frame.size))
        host.wantsLayer = true
        host.appearance = NSAppearance(named: appearance)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.addSubview(view)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        CATransaction.flush()

        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        host.layer?.render(in: context)
        context.restoreGState()
    }

    private static func write(_ image: CGImage, _ name: String, _ directory: URL) {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        let url = directory.appendingPathComponent("\(name).png")
        try? data.write(to: url)
        print(url.path)
    }
}
