import AppKit
import ArtefactBarCore
import SwiftUI

/// `--snapshot <dir>`: render the panel from invented artefacts to light.png and dark.png, for review.
/// Uses an offscreen AppKit window rather than ImageRenderer, so the search field renders as it ships.
@MainActor
enum Snapshot {
    static let today = Day(year: 2030, month: 3, day: 14)

    static func date(year: Int, month: Int, day: Int, hour: Int = 11) -> Date {
        Calendar.current.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? Date()
    }

    static func artefacts() -> [Artefact] {
        func a(
            _ id: String, _ title: String, _ day: Int, pinned: Bool = false,
            kind: String = "web page"
        )
            -> Artefact
        {
            // Days after the 14th are in February, so the list spans more than a month.
            let d = Day(year: 2030, month: day > 14 ? 2 : 3, day: day)
            return Artefact(
                url: "https://claude.ai/artifact/Example\(id)", title: title, updatedOn: d,
                pinned: pinned,
                kind: kind)
        }
        return [
            a("01", "Build Tracker - Garden Shed", 14),
            a("02", "Build Tracker - Bird Table", 10, pinned: true),
            a("03", "Build Tracker - Rain Barrel", 3),
            a("04", "Allotment Strategy 2031", 13, pinned: true),
            a("05", "Roadmap for the Pond", 20),
            a("06", "Recipe Cards", 12, kind: "Doc"),
            a("07", "Bike Rack Mockup", 9),
            a("08", "Tool Library Wireframes", 7),
            a("09", "Village Fete Budget", 14, pinned: true),
            a("10", "Choir Rota Prototype", 11),
            a("11", "Reading Group Notes", 5, kind: "Doc"),
            a("16", "Reading Group Notes", 18, kind: "Doc"),
            a("12", "Hedge Talk", 25, kind: "Slides"),
            Artefact(
                url: "https://claude.ai/artifact/Example13", title: "Orchard Strategy 2029",
                updatedOn: Day(year: 2030, month: 1, day: 20)),
            Artefact(
                url: "https://claude.ai/artifact/Example14", title: "Parish Newsletter",
                updatedOn: nil, kind: "Doc", shared: true),
            Artefact(
                url: "https://claude.ai/artifact/Example15", title: "Footpath Map",
                updatedOn: nil, shared: true),
        ]
    }

    static func categories() -> CategoryConfig {
        CategoryConfig(
            rules: [
                .init(category: "Build Trackers", match: "^Build Tracker", symbol: "hammer"),
                .init(category: "Strategy", match: "Strategy|Roadmap", symbol: "map"),
                .init(
                    category: "Prototypes", match: "Mockup|Wireframe|Prototype",
                    symbol: "square.on.square"),
            ],
            renamed: ["https://claude.ai/artifact/Example06": "Recipe Cards, autumn"])
    }

    /// A shared artefact opened from the panel since the sync (so it leads Recent), with a pin waiting.
    static func opens(_ now: Date) -> (OpenHistory, PinQueue) {
        let footpath = artefacts().first { $0.url.hasSuffix("Example15") }
        var history = OpenHistory()
        var pins = PinQueue()
        if let footpath {
            history.record(footpath, at: now.addingTimeInterval(-3600))
            pins.request(footpath, pin: true, at: now.addingTimeInterval(-60))
        }
        return (history, pins)
    }

    /// The snapshot's fixed "now": a morning in March 2030.
    static var now: Date {
        Calendar.current.date(from: DateComponents(year: 2030, month: 3, day: 14, hour: 11))
            ?? Date()
    }

    /// Writes the invented library (manifest, categories, opens and a waiting pin) under `home`
    /// and returns a store reading it, with the snapshot's clock.
    static func libraryStore(in home: URL) -> Store? {
        let paths = Paths(home: home)
        let now = Self.now
        let manifest = Manifest(
            syncedAt: now.addingTimeInterval(-2 * 3600), source: "snapshot", artefacts: artefacts(),
            order: Manifest.openedOrder)
        do {
            try FileManager.default.createDirectory(
                at: paths.support, withIntermediateDirectories: true)
            try manifest.encoded().write(to: paths.manifest(AppConfig()))
            try JSONEncoder().encode(categories()).write(to: paths.categories(AppConfig()))
            let (history, pins) = opens(now)
            try history.write(to: paths.opens)
            try pins.write(to: paths.pins)
        } catch {
            print("snapshot: \(error.localizedDescription)")
            return nil
        }
        let store = Store(paths: paths)
        store.reload()
        store.now = now
        return store
    }

    static func render(to dir: URL) -> Bool {
        let home = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
            "artefact-bar-snapshot")
        let now = Self.now
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let store = libraryStore(in: home) else { return false }
        store.expanded = [
            Sections.categoryID("Build Trackers"), Sections.categoryID("Strategy"),
            Sections.sharedID,
        ]
        store.selection = 1

        var ok = true
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            ok = draw(store, to: dir.appendingPathComponent("\(name).png"), appearance) && ok
        }

        // The menu bar mark, enlarged.
        if let mark = Mark.png() {
            ok = ((try? mark.write(to: dir.appendingPathComponent("mark.png"))) != nil) && ok
        } else {
            ok = false
        }
        if let dot = Mark.png(dot: true) {
            ok = ((try? dot.write(to: dir.appendingPathComponent("mark-new.png"))) != nil) && ok
        } else {
            ok = false
        }
        if let open = Mark.png(colour: T.markColour(AppConfig())) {
            ok = ((try? open.write(to: dir.appendingPathComponent("mark-open.png"))) != nil) && ok
        } else {
            ok = false
        }
        if let shuffle = Mark.png(frames: T.markShuffleFrames) {
            ok =
                ((try? shuffle.write(to: dir.appendingPathComponent("mark-shuffle.png"))) != nil)
                && ok
        } else {
            ok = false
        }

        // The first thing a new install shows: no manifest yet.
        let emptyHome = home.appendingPathComponent("empty")
        try? FileManager.default.removeItem(at: emptyHome)
        let empty = Store(paths: Paths(home: emptyHome))
        empty.reload()
        empty.now = now
        ok = draw(empty, to: dir.appendingPathComponent("empty-light.png"), .aqua) && ok

        // Four kinds of user, with and without suggested categories.
        ok = Personas.render(to: dir, home: home.appendingPathComponent("personas"), now: now) && ok
        return ok
    }

    static func draw(_ store: Store, to file: URL, _ appearance: NSAppearance.Name) -> Bool {
        guard
            let png = image(of: store, appearance)?.representation(using: .png, properties: [:])
        else { return false }
        do {
            try png.write(to: file)
            print("snapshot: wrote \(file.path)")
            return true
        } catch {
            print("snapshot: \(error.localizedDescription)")
            return false
        }
    }

    /// The whole panel, with its margin, as a bitmap at `T.snapshotScale`.
    static func image(of store: Store, _ appearance: NSAppearance.Name) -> NSBitmapImageRep? {
        let view = PanelView(store: store, scrolls: false).raised(edge: T.edge)
            .padding(T.panelMargin).background(T.ground)
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: appearance)
        let size = host.fittingSize
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
            backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        host.display()
        return bitmap(of: host, scale: T.snapshotScale)
    }

    /// Renders the view again into a bitmap `factor` times its point size, for a sharp PNG.
    static func bitmap(of view: NSView, scale factor: CGFloat) -> NSBitmapImageRep? {
        let pixels = NSSize(width: view.bounds.width * factor, height: view.bounds.height * factor)
        guard
            let out = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(pixels.width),
                pixelsHigh: Int(pixels.height),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        out.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: out)
        return out
    }
}
