import AppKit
import ArtefactBarCore
import SwiftUI

/// The demo video's frames, rendered offscreen from invented libraries: the same panel the
/// snapshots draw, in a menu bar strip, with the mark's shuffle, search, a right-click menu, the
/// suggestion card, and light and dark. Never a screen recording, so no real artefact can appear.
/// `ArtefactBar --media <dir>` writes `frame-NNNN.png` and `frames.txt` (an ffmpeg concat list);
/// `scripts/make-media.sh` encodes them.
@MainActor
enum Media {
    /// One moment of the demo. A frame with no panel shows the menu bar alone.
    struct Moment {
        var panel: NSBitmapImageRep?
        var alpha: CGFloat = 1
        var fan: CGFloat = T.markFan
        var open = false
        var dark = false
        var menu: [String] = []
        var pointer: CGPoint?  // in points from the panel image's top left
        var seconds: Double
    }

    static let rowMenu = ["Open", "Copy link", "Pin", "Rename…", "Move to category", "Hide"]

    static func render(to dir: URL) -> Bool {
        let fm = FileManager.default
        try? fm.removeItem(at: dir)
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) } catch {
            print("media: \(error.localizedDescription)")
            return false
        }
        let home = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
            "artefact-bar-media")
        try? fm.removeItem(at: home)
        guard let library = Snapshot.libraryStore(in: home.appendingPathComponent("library")),
            let author = Personas.scenes.first(where: { $0.name == "persona-3-author-offer" }),
            let offer = Personas.prepared(author, home: home, now: Snapshot.now),
            let keptScene = Personas.scenes.first(where: { $0.name == "persona-3-author-kept" }),
            let kept = Personas.prepared(keptScene, home: home, now: Snapshot.now)
        else { return false }

        let light = NSAppearance.Name.aqua
        let dark = NSAppearance.Name.darkAqua
        func shot(_ store: Store, _ appearance: NSAppearance.Name) -> NSBitmapImageRep? {
            Snapshot.image(of: store, appearance)
        }
        func pointer(row: Int) -> CGPoint {
            CGPoint(x: T.panelWidth / 2, y: T.mediaFirstRow + T.mediaRowStep * CGFloat(row))
        }

        var moments: [Moment] = [Moment(seconds: 0.9)]

        // 1. Click on the mark: it shuffles, in the app's orange, and the panel fades in.
        library.expanded = []
        library.selection = 0
        library.entered = true
        guard let opening = shot(library, light) else { return false }
        let frames = Int((T.markShuffle * T.mediaFrameRate).rounded(.up))
        for i in 0..<frames {
            let progress = Double(i + 1) / Double(frames)
            moments.append(
                Moment(
                    panel: opening, alpha: CGFloat(min(1, progress * 1.5)),
                    fan: Mark.shuffleFan(at: progress), open: true,
                    seconds: 1 / T.mediaFrameRate))
        }
        moments.append(Moment(panel: opening, open: true, seconds: 1.0))

        // 2. Arrow down twice.
        for row in 1...2 {
            library.selection = row
            guard let image = shot(library, light) else { return false }
            moments.append(Moment(panel: image, open: true, seconds: 0.6))
        }

        // 3. Type "build": the list filters to what matches.
        for text in ["b", "bu", "bui", "buil", "build"] {
            library.query = text
            guard let image = shot(library, light) else { return false }
            moments.append(Moment(panel: image, open: true, seconds: text == "build" ? 1.3 : 0.25))
        }
        library.query = ""
        library.selection = 2
        guard let browsing = shot(library, light) else { return false }
        moments.append(Moment(panel: browsing, open: true, seconds: 0.5))

        // 4. Right-click a row: the menu (a drawn stand-in for the system's) with the pointer.
        moments.append(
            Moment(panel: browsing, open: true, pointer: pointer(row: 2), seconds: 0.6))
        moments.append(
            Moment(
                panel: browsing, open: true, menu: rowMenu, pointer: pointer(row: 2),
                seconds: 2.2))

        // 5. A bigger library with no categories: the suggestion card, then Keep.
        offer.selection = 0
        guard let card = shot(offer, light) else { return false }
        moments.append(Moment(panel: card, open: true, seconds: 2.4))
        kept.selection = 0
        guard let sorted = shot(kept, light) else { return false }
        moments.append(Moment(panel: sorted, open: true, seconds: 1.8))

        // 6. The same panel in dark.
        library.selection = 1
        guard let night = shot(library, dark) else { return false }
        moments.append(Moment(panel: night, open: true, dark: true, seconds: 2.2))
        moments.append(Moment(dark: true, seconds: 0.6))

        guard let lightCard = shot(offer, light),
            let darkCard = shot(offer, dark)
        else { return false }
        return write(moments, to: dir)
            && stillBesideItself(
                lightCard, darkCard, to: dir.appendingPathComponent("suggestions.png"))
            && MarkMedia.write(to: dir.appendingPathComponent("mark"))
    }

    /// Two renders of one panel, light then dark, side by side on one PNG. Same pixel scale as
    /// the panel images, so it stays sharp when shown at its point size.
    static func stillBesideItself(_ left: NSBitmapImageRep, _ right: NSBitmapImageRep, to file: URL)
        -> Bool
    {
        let size = NSSize(width: left.size.width + right.size.width, height: left.size.height)
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: left.pixelsWide + right.pixelsWide,
                pixelsHigh: left.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return false }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let transform = NSAffineTransform()
        transform.scale(by: T.snapshotScale)
        transform.concat()
        left.draw(in: NSRect(origin: .zero, size: left.size))
        right.draw(
            in: NSRect(origin: CGPoint(x: left.size.width, y: 0), size: right.size))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        do { try png.write(to: file) } catch {
            print("media: \(error.localizedDescription)")
            return false
        }
        return true
    }

    /// Draws each moment and writes the PNGs and the concat list.
    static func write(_ moments: [Moment], to dir: URL) -> Bool {
        let tallest = moments.compactMap { $0.panel?.size.height }.max() ?? 0
        let width = moments.compactMap { $0.panel?.size.width }.max() ?? T.panelWidth
        let size = NSSize(width: width, height: T.mediaBar + tallest)
        var list = ""
        for (i, moment) in moments.enumerated() {
            let name = String(format: "frame-%04d.png", i + 1)
            guard let png = frame(moment, size: size)?.representation(using: .png, properties: [:])
            else { return false }
            do { try png.write(to: dir.appendingPathComponent(name)) } catch {
                print("media: \(error.localizedDescription)")
                return false
            }
            list += "file '\(name)'\nduration \(moment.seconds)\n"
        }
        // The concat demuxer ignores the last duration unless the file is repeated.
        list += "file '\(String(format: "frame-%04d.png", moments.count))'\n"
        do {
            try list.write(
                to: dir.appendingPathComponent("frames.txt"), atomically: true, encoding: .utf8)
        } catch {
            print("media: \(error.localizedDescription)")
            return false
        }
        print("media: wrote \(moments.count) frames to \(dir.path)")
        return true
    }

    static func frame(_ m: Moment, size: NSSize) -> NSBitmapImageRep? {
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
        let name: NSAppearance.Name = m.dark ? .darkAqua : .aqua
        guard let appearance = NSAppearance(named: name) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let transform = NSAffineTransform()
        transform.scale(by: scale)
        transform.concat()
        appearance.performAsCurrentDrawingAppearance {
            let full = NSRect(origin: .zero, size: size)
            T.ns(T.ground).setFill()
            full.fill()
            // The panel, top-aligned under the strip. AppKit's y runs up, so work from the top.
            if let panel = m.panel {
                let rect = NSRect(
                    x: (size.width - panel.size.width) / 2,
                    y: size.height - T.mediaBar - panel.size.height,
                    width: panel.size.width, height: panel.size.height)
                panel.draw(
                    in: rect, from: .zero, operation: .sourceOver, fraction: m.alpha,
                    respectFlipped: false, hints: nil)
            }
            // The menu bar strip with the mark.
            let strip = NSRect(
                x: 0, y: size.height - T.mediaBar, width: size.width, height: T.mediaBar)
            T.ns(T.panel).setFill()
            strip.fill()
            T.ns(T.hair).setFill()
            NSRect(x: 0, y: strip.minY, width: size.width, height: T.hairline).fill()
            let ink = m.open ? T.markColour(AppConfig()) : T.ns(T.ink)
            let mark = Mark.image(fan: m.fan, colour: ink)
            mark.draw(
                in: NSRect(
                    x: size.width - T.mediaMarkInset,
                    y: strip.minY + (T.mediaBar - T.markSize) / 2, width: T.markSize,
                    height: T.markSize))
            drawOverlay(m, panelTop: size.height - T.mediaBar, width: size.width)
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// The pointer dot and the stand-in menu, placed from the panel's top-left corner.
    static func drawOverlay(_ m: Moment, panelTop: CGFloat, width: CGFloat) {
        guard let p = m.pointer else { return }
        let x = (width - T.panelWidth) / 2 + p.x
        let y = panelTop - p.y
        if !m.menu.isEmpty {
            let height = T.mediaMenuRow * CGFloat(m.menu.count) + T.tight * 2
            let box = NSRect(x: x, y: y - height, width: T.mediaMenuWidth, height: height)
            let path = NSBezierPath(
                roundedRect: box, xRadius: T.radiusBox, yRadius: T.radiusBox)
            T.ns(T.panel).setFill()
            path.fill()
            T.ns(T.edge).setStroke()
            path.lineWidth = T.hairline
            path.stroke()
            for (i, item) in m.menu.enumerated() {
                let top = box.maxY - T.tight - T.mediaMenuRow * CGFloat(i)
                let row = NSRect(
                    x: box.minX + T.tight, y: top - T.mediaMenuRow,
                    width: box.width - T.tight * 2, height: T.mediaMenuRow)
                if item == "Move to category" {
                    T.ns(T.selected).setFill()
                    NSBezierPath(
                        roundedRect: row, xRadius: T.radiusControl, yRadius: T.radiusControl
                    )
                    .fill()
                }
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: T.mediaMenuFont, .foregroundColor: T.ns(T.ink),
                ]
                let label = item as NSString
                let height = label.size(withAttributes: attributes).height
                label.draw(
                    at: NSPoint(x: row.minX + T.gap, y: row.midY - height / 2),
                    withAttributes: attributes)
                if item == "Move to category" {
                    ("\u{203A}" as NSString).draw(
                        at: NSPoint(x: row.maxX - T.gap - T.padBox, y: row.midY - height / 2),
                        withAttributes: attributes)
                }
            }
        }
        T.ns(T.ink).withAlphaComponent(T.mediaPointerAlpha).setFill()
        NSBezierPath(
            ovalIn: NSRect(
                x: x - T.mediaPointer / 2, y: y - T.mediaPointer / 2, width: T.mediaPointer,
                height: T.mediaPointer)
        ).fill()
    }
}
