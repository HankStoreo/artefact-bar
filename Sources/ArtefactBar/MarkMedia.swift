import AppKit
import ArtefactBarCore

/// The mark's video frames, rendered offscreen: the mark several times menu bar size on a plain
/// strip, light and dark side by side. Idle, a click (the item highlights, the cards turn orange
/// and shuffle), the breathing while a sync runs, and the dot for something new. Drawn from
/// `Mark`, so it cannot drift from the app. `Media.render` writes these to `<dir>/mark/`.
@MainActor
enum MarkMedia {
    struct Moment {
        var fan = T.markFan
        var tint: CGFloat = 0  // 0 menu bar ink, 1 the open colour
        var highlight = false
        var dot = false
        var caption: String
        var seconds: Double
    }

    static func timeline() -> [Moment] {
        let step = 1 / T.mediaMarkFrameRate
        var out: [Moment] = [Moment(caption: "Idle", seconds: 0.7)]

        // Click: the item lights, then the cards shuffle as they turn orange.
        out.append(Moment(highlight: true, caption: "Click", seconds: 0.15))
        let shuffle = Int((T.markShuffle / step).rounded(.up))
        for i in 1...shuffle {
            let p = Double(i) / Double(shuffle)
            let tint = CGFloat(min(1, p * T.markShuffle / T.markTint))
            out.append(
                Moment(
                    fan: Mark.shuffleFan(at: p), tint: tint, highlight: true, caption: "Click",
                    seconds: step))
        }
        out.append(Moment(tint: 1, highlight: true, caption: "Click", seconds: 0.9))

        // Panel closes: the highlight goes and the colour fades back.
        let fade = Int((T.markTint / step).rounded(.up))
        for i in 1...fade {
            out.append(
                Moment(tint: 1 - CGFloat(i) / CGFloat(fade), caption: "Click", seconds: step))
        }
        out.append(Moment(caption: "Syncing", seconds: 0.3))

        // A sync runs: the fan breathes.
        let breaths = Int((T.markSyncPeriod * Double(T.mediaMarkSyncRuns) / step).rounded())
        for i in 1...breaths {
            out.append(
                Moment(
                    fan: Mark.syncFan(after: Double(i) * step), caption: "Syncing", seconds: step))
        }

        // Done, and there is something new.
        out.append(Moment(dot: true, caption: "Something new", seconds: 1.6))
        return out
    }

    static func write(to dir: URL) -> Bool {
        let fm = FileManager.default
        try? fm.removeItem(at: dir)
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) } catch {
            print("media: \(error.localizedDescription)")
            return false
        }
        var list = ""
        let moments = timeline()
        for (i, moment) in moments.enumerated() {
            let name = String(format: "frame-%04d.png", i + 1)
            guard let png = frame(moment)?.representation(using: .png, properties: [:]) else {
                return false
            }
            do { try png.write(to: dir.appendingPathComponent(name)) } catch {
                print("media: \(error.localizedDescription)")
                return false
            }
            list += "file '\(name)'\nduration \(moment.seconds)\n"
        }
        list += "file '\(String(format: "frame-%04d.png", moments.count))'\n"
        do {
            try list.write(
                to: dir.appendingPathComponent("frames.txt"), atomically: true, encoding: .utf8)
        } catch {
            print("media: \(error.localizedDescription)")
            return false
        }
        print("media: wrote \(moments.count) mark frames to \(dir.path)")
        return true
    }

    /// Light strip on the left, dark on the right, each with its caption underneath.
    static func frame(_ m: Moment) -> NSBitmapImageRep? {
        let half = NSSize(
            width: T.mediaMarkStrip.width, height: T.mediaMarkStrip.height + T.mediaMarkCaption)
        let size = NSSize(width: half.width * 2, height: half.height)
        let scale = T.snapshotScale
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let transform = NSAffineTransform()
        transform.scale(by: scale)
        transform.concat()
        for (index, name) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
            guard let appearance = NSAppearance(named: name) else { return nil }
            let origin = CGPoint(x: half.width * CGFloat(index), y: 0)
            appearance.performAsCurrentDrawingAppearance {
                draw(m, in: NSRect(origin: origin, size: half), dark: name == .darkAqua)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func draw(_ m: Moment, in area: NSRect, dark: Bool) {
        T.ns(T.ground).setFill()
        area.fill()
        let strip = NSRect(
            x: area.minX, y: area.maxY - T.mediaMarkStrip.height, width: area.width,
            height: T.mediaMarkStrip.height)
        T.ns(T.panel).setFill()
        strip.fill()
        T.ns(T.hair).setFill()
        NSRect(x: strip.minX, y: strip.minY, width: strip.width, height: T.hairline).fill()

        let ink = dark ? T.markInkDark : T.markInkLight
        if m.highlight {
            ink.withAlphaComponent(T.mediaMarkHighlightAlpha).setFill()
            let box = NSRect(
                x: strip.midX - T.mediaMarkHighlight.width / 2,
                y: strip.midY - T.mediaMarkHighlight.height / 2,
                width: T.mediaMarkHighlight.width, height: T.mediaMarkHighlight.height)
            NSBezierPath(
                roundedRect: box, xRadius: T.mediaMarkHighlightRadius,
                yRadius: T.mediaMarkHighlightRadius
            ).fill()
        }
        var open = T.markColour(AppConfig())
        open = open.usingColorSpace(.sRGB) ?? open
        let colour = ink.blended(withFraction: m.tint, of: open) ?? open
        let side = T.markSize * T.mediaMarkScale
        Mark.image(fan: m.fan, dot: m.dot, colour: colour).draw(
            in: NSRect(
                x: strip.midX - side / 2, y: strip.midY - side / 2, width: side, height: side))

        let attributes: [NSAttributedString.Key: Any] = [
            .font: T.mediaMarkCaptionFont, .foregroundColor: T.ns(T.inkDim),
        ]
        let label = m.caption as NSString
        let text = label.size(withAttributes: attributes)
        label.draw(
            at: NSPoint(
                x: area.midX - text.width / 2, y: area.minY + (T.mediaMarkCaption - text.height) / 2
            ),
            withAttributes: attributes)
    }
}
