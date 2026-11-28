import AppKit

/// The menu bar mark: a hand of three cards, fanned. Drawn in code as a template image, so macOS
/// tints it for light, dark and highlighted menu bars. An original mark; it borrows no one's logo.
enum Mark {
    /// `fan` is how far each outer card turns, in degrees; at rest, `T.markFan`. `dot` marks
    /// something new since the panel last opened.
    /// With `colour`, the cards are drawn in it rather than as a template (the panel is open).
    static func image(fan: CGFloat = T.markFan, dot: Bool = false, colour: NSColor? = nil)
        -> NSImage
    {
        let size = NSSize(width: T.markSize, height: T.markSize)
        let image = NSImage(size: size, flipped: false) { _ in
            draw(fan: fan, dot: dot, colour: colour)
            return true
        }
        image.isTemplate = colour == nil
        image.accessibilityDescription = dot ? "Artefacts, something new" : "Artefacts"
        return image
    }

    /// Back cards first; each card clears a gap round itself, so the one in front stands apart.
    static func draw(fan: CGFloat = T.markFan, dot: Bool = false, colour: NSColor? = nil) {
        guard let context = NSGraphicsContext.current else { return }
        let card = NSRect(
            x: -T.markCard.width / 2, y: 0, width: T.markCard.width, height: T.markCard.height)
        let gap = card.insetBy(dx: -T.markGap, dy: -T.markGap)
        (colour ?? T.markInk).setFill()
        for turn in [fan, 0, -fan] {
            context.saveGraphicsState()
            let t = NSAffineTransform()
            t.translateX(by: T.markSize / 2, yBy: T.markPivotY)
            t.rotate(byDegrees: turn)
            t.concat()
            context.compositingOperation = .clear
            let r = T.markCardRadius + T.markGap
            NSBezierPath(roundedRect: gap, xRadius: r, yRadius: r).fill()
            context.compositingOperation = .sourceOver
            NSBezierPath(roundedRect: card, xRadius: T.markCardRadius, yRadius: T.markCardRadius)
                .fill()
            context.restoreGraphicsState()
        }
        guard dot else { return }
        context.compositingOperation = .clear
        NSBezierPath(ovalIn: T.markDot.insetBy(dx: -T.markGap, dy: -T.markGap)).fill()
        context.compositingOperation = .sourceOver
        NSBezierPath(ovalIn: T.markDot).fill()
    }

    /// The fan's turn `elapsed` seconds into a sync: closes part way and opens, over and over.
    static func syncFan(after elapsed: Double) -> CGFloat {
        let eased = (1 - cos(elapsed / T.markSyncPeriod * 2 * .pi)) / 2
        return T.markFan - (T.markFan - T.markSyncFan) * CGFloat(eased)
    }

    /// The fan's turn at `progress` (0 to 1) through the shuffle: closes, then deals out again.
    static func shuffleFan(at progress: Double) -> CGFloat {
        let p = min(max(progress, 0), 1)
        let eased = (1 - cos(p * 2 * .pi)) / 2  // 0 at both ends, 1 halfway
        return T.markFan * CGFloat(1 - eased)
    }

    /// mark.png (`frames` 1): the mark, enlarged, black on clear, for review alongside the panel
    /// snapshots. With more frames, the shuffle from start to end, left to right.
    static func png(frames: Int = 1, dot: Bool = false, colour: NSColor? = nil) -> Data? {
        let side = Int(T.markSize * T.markSnapshotScale)
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: side * frames, pixelsHigh: side,
                bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let t = NSAffineTransform()
        t.scale(by: T.markSnapshotScale)
        t.concat()
        for i in 0..<frames {
            let progress = frames > 1 ? Double(i) / Double(frames - 1) : 1
            draw(fan: shuffleFan(at: progress), dot: dot, colour: colour)
            let step = NSAffineTransform()
            step.translateX(by: T.markSize, yBy: 0)
            step.concat()
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
