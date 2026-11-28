// The app's one token file: every colour, size, spacing, radius, shadow and timing is set here once.
// Values are copied from a design system's token file (tokens.json v0.2, default skin, compact density)
// so the app depends on nothing at build or run time. ThemeTests fails if a literal of these kinds
// appears in any other file under Sources/ArtefactBar.

import AppKit
import ArtefactBarCore
import SwiftUI

enum T {
    // One system font: body about 12.5, secondary 11, headings set apart by weight.
    static let body = Font.system(size: 12.5)
    static let bodyStrong = Font.system(size: 12.5, weight: .semibold)
    static let small = Font.system(size: 11)
    static let smallStrong = Font.system(size: 11, weight: .semibold)
    static let mono = Font.system(size: 11).monospacedDigit()
    static let icon = Font.system(size: 11)
    static let iconSmall = Font.system(size: 9, weight: .semibold)

    // One narrow spacing value between objects; half of it inside a row.
    static let gap: CGFloat = 8
    static let tight: CGFloat = 4
    static let panelWidth: CGFloat = 420
    static let panelMargin: CGFloat = 14  // room for the panel's own shadow
    // The list grows with its content up to a share of the screen's height, then scrolls.
    static let listScreenShare: CGFloat = 0.85
    static let panelChrome: CGFloat = 140  // search, footer and margins around the list
    static let listFallbackHeight: CGFloat = 520  // no screen known (snapshot, headless)
    @MainActor static var listMaxHeight: CGFloat {
        guard let h = NSScreen.main?.visibleFrame.height else { return listFallbackHeight }
        return max(listFallbackHeight, h * listScreenShare - panelChrome)
    }
    static let iconColumn: CGFloat = 16
    static let timeColumn: CGFloat = 70  // "yesterday" in the small size
    static let padBox: CGFloat = 12  // inside a container
    static let menuInset: CGFloat = 60  // where the keyboard menus open, from the panel's top-left
    static let padRowV: CGFloat = 3
    static let padRowH: CGFloat = 6
    static let padFieldV: CGFloat = 5
    static let padToolV: CGFloat = 3
    static let padToolH: CGFloat = 8
    static let newDot: CGFloat = 5
    static let selectedBarWidth: CGFloat = 3

    // Controls get slightly rounded corners, smaller than a container's.
    static let radiusControl: CGFloat = 3
    static let radiusBox: CGFloat = 8
    static let hairline: CGFloat = 1

    // A raised box's shadow is its edge colour.
    static let shadowRadius: CGFloat = 8
    static let shadowOpacity: Double = 0.45
    static let shadowY: CGFloat = 2
    // A tile (one group inside the list) has a smaller lift than the panel.
    static let tileShadowRadius: CGFloat = 2
    static let tileShadowOpacity: Double = 0.6
    static let tileShadowY: CGFloat = 1

    // One easing curve (ease 0.22, 0.61, 0.36, 1), 240 ms.
    static let ease = Animation.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.24)
    // Rows settle in turn when a fold opens: each fades in over 180 ms, 40 ms after the one above;
    // the first five step, the rest arrive with the fifth, so a long list never waits. Opacity only.
    static let settle = Animation.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.18)
    static let settleStep: Double = 0.046  // 40 ms, 15% slower
    static let settleSteps = 5
    // An open fold's caret turns a quarter.
    static let foldTurn = Angle.degrees(90)
    // The list has no scroll bar; an edge with more beyond it fades into the ground over this height.
    static let scrollFade: CGFloat = 20
    static let copiedHold: Double = 1.2  // how long "Link copied" shows
    static let noticeHold: Double = 2.5  // how long "… : done" shows after a change
    static let busyRetry: Double = 60  // wait before retrying when another sync was running
    static let iconRefresh: Double = 300  // seconds between menu bar icon checks

    // The menu bar mark (Mark.swift): three cards fanned from one point, a gap cut between them.
    static let markSize: CGFloat = 18  // points, the menu bar's icon box
    static let markCard = CGSize(width: 7.6, height: 12.8)
    static let markCardRadius: CGFloat = 1.5
    static let markGap: CGFloat = 1.2  // clear space cut round each card that lies in front
    static let markFan: CGFloat = 24  // degrees each outer card turns from the middle one
    static let markPivotY: CGFloat = 1.2  // the fan's turning point, above the box's foot
    static let markSnapshotScale: CGFloat = 8  // mark.png, for review
    // On open, the fan closes to one squared card and deals out again.
    static let markShuffle: Double = 0.36  // seconds, closed and open again
    static let markFrame: Double = 1.0 / 60  // seconds between frames
    static let markShuffleFrames = 7  // frames in mark-shuffle.png
    // While a sync runs, the fan slowly closes part way and opens again.
    // Degrees at the closed end; with Reduce Motion the fan holds here instead.
    static let markSyncFan: CGFloat = 10
    static let markSyncPeriod: Double = 1.4  // seconds, open to open
    // The dot for something new since the panel last opened, cut into the top right corner.
    static let markDot = NSRect(x: 13.4, y: 13.4, width: 4.4, height: 4.4)
    // The cards while the panel is open: the app's own orange, light and dark menu bars.
    static let markOpen = NSColor(name: nil) { a in
        let v: UInt32 = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 0xE8853A : 0xB35300
        return rgb(v)
    }
    static func rgb(_ v: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    static func markColour(_ c: AppConfig) -> NSColor {
        c.markRGB.map { NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1) }
            ?? markOpen
    }
    static let markInk = NSColor.black  // a template image keeps only the alpha; macOS tints it
    // The fade between the menu bar's ink and the open colour, each way.
    static let markTint: Double = 0.24  // seconds
    static let markInkLight = NSColor.black  // a template mark on a light menu bar
    static let markInkDark = NSColor.white  // and on a dark one

    // The demo video (Media.swift): a menu bar strip over the panel, a mock of the system's
    // right-click menu, and a dot for the pointer.
    static let mediaBar: CGFloat = 26  // menu bar strip height
    static let mediaMarkInset: CGFloat = 70  // the mark's distance from the right edge
    static let mediaFirstRow: CGFloat = 116  // first row's centre, from the panel image's top
    static let mediaRowStep: CGFloat = 25.17
    static let mediaMenuWidth: CGFloat = 170
    static let mediaMenuRow: CGFloat = 22
    @MainActor static var mediaMenuFont: NSFont { NSFont.systemFont(ofSize: 13) }
    static let mediaPointer: CGFloat = 12
    static let mediaPointerAlpha: CGFloat = 0.4
    static let mediaFrameRate: Double = 15  // shuffle frames per second
    // The mark video (MarkMedia.swift): the mark several times menu bar size on a plain strip.
    static let mediaMarkScale: CGFloat = 5
    static let mediaMarkStrip = CGSize(width: 260, height: 110)  // one strip, light or dark
    static let mediaMarkCaption: CGFloat = 28  // caption band under each strip
    static let mediaMarkHighlight = CGSize(width: 120, height: 94)  // the pressed menu bar item
    static let mediaMarkHighlightRadius: CGFloat = 14
    static let mediaMarkHighlightAlpha: CGFloat = 0.2
    @MainActor static var mediaMarkCaptionFont: NSFont { NSFont.systemFont(ofSize: 13) }
    static let mediaMarkFrameRate: Double = 30  // frames per second while something moves
    static let mediaMarkSyncRuns = 2  // breaths shown
    /// A token as an AppKit colour, for drawing outside SwiftUI.
    static func ns(_ colour: Color) -> NSColor { NSColor(colour) }

    // Snapshot output scale (2x, as a Retina screen).
    static let snapshotScale: CGFloat = 2

    // Colours, light and dark (default skin and status tokens).
    static let panel = dyn(0xFFFFFF, 0x121419)
    static let ground = dyn(0xF6F5F2, 0x0D0F13)
    static let ink = dyn(0x0B0B0B, 0xE4E5E7)
    static let inkBody = dyn(0x222222, 0xC6C8CC)
    static let inkDim = dyn(0x55544F, 0xA7A9AF)
    static let inkFaint = dyn(0x66655F, 0x9A9CA3)
    // Icons: a step softer than faint text, 3:1 or more on every surface.
    static let iconInk = dyn(0x7F7E78, 0x80838B)
    // Marks the selected row: 3:1 or more against the panel.
    static let selectedBar = dyn(0x55544F, 0xA7A9AF)
    static let hair = dyn(0xE5E4E0, 0x1D1F25)
    static let edge = dyn(0xC8C7C1, 0x363940)  // the grey container edge
    static let field = dyn(0xF6F5F2, 0x0D0F13)  // fields are set in: ground colour inside a panel
    static let hover = dyn(0xF0EFEB, 0x1A1D23)
    static let selected = dyn(0xE5E4E0, 0x262A31)
    static let warn = dyn(0x8A5D00, 0xD9A23F)  // yellow: stale, last sync failed
    static let alert = dyn(0xAE2E24, 0xEB6B64)  // red: a real problem only
    static let fresh = dyn(0x2F7D4A, 0x5DB37A)  // the "updated today" dot

    private static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(
            nsColor: NSColor(name: nil) { a in
                let v = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return NSColor(
                    srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255,
                    blue: CGFloat(v & 0xFF) / 255, alpha: 1)
            })
    }
}

extension View {
    /// A raised container: panel background, edge in `edge`, shadow in the same colour.
    /// The shadow sits on the background shape only; on the whole view it would fall on every row.
    func raised(edge: Color) -> some View {
        background(
            RoundedRectangle(cornerRadius: T.radiusBox).fill(T.panel)
                .shadow(color: edge.opacity(T.shadowOpacity), radius: T.shadowRadius, y: T.shadowY)
        )
        .overlay(
            RoundedRectangle(cornerRadius: T.radiusBox).strokeBorder(edge, lineWidth: T.hairline))
    }
}

extension View {
    /// A tile: one group of the list, lifted a little off the ground colour behind it.
    func tile() -> some View {
        background(
            RoundedRectangle(cornerRadius: T.radiusBox).fill(T.panel)
                .shadow(
                    color: T.edge.opacity(T.tileShadowOpacity), radius: T.tileShadowRadius,
                    y: T.tileShadowY)
        )
        .overlay(
            RoundedRectangle(cornerRadius: T.radiusBox).strokeBorder(T.hair, lineWidth: T.hairline))
    }
}

/// A quiet tool button: text only, a faint box on hover and press.
struct ToolButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(T.small)
            .foregroundStyle(T.inkDim)
            .padding(.vertical, T.padToolV)
            .padding(.horizontal, T.padToolH)
            .background(
                RoundedRectangle(cornerRadius: T.radiusControl).fill(
                    c.isPressed ? T.selected : T.hover)
            )
            .overlay(
                RoundedRectangle(cornerRadius: T.radiusControl).strokeBorder(
                    T.hair, lineWidth: T.hairline))
    }
}
