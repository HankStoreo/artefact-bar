import AppKit
import ArtefactBarCore
import Foundation

/// Invented libraries for four kinds of user, rendered by `--snapshot` so category changes can be
/// judged by eye. Every title, ID and date is made up.
@MainActor
enum Personas {
    struct Scene {
        let name: String
        let artefacts: [Artefact]
        var categories = CategoryConfig()
        var suggestions: Suggestions?
        var expanded: Set<String> = []
        var editing = false
    }

    static func artefact(_ id: String, _ title: String, _ day: Int, shared: Bool = false)
        -> Artefact
    {
        // Days count back from the snapshot's 14 March, so the library spans a few months.
        let date = Calendar.current.date(
            byAdding: .day, value: -day, to: Snapshot.date(year: 2030, month: 3, day: 14))
        let d = date.map { Day($0, calendar: .current) }
        return Artefact(
            url: "https://claude.ai/artifact/Persona\(id)", title: title,
            updatedOn: shared ? nil : d, shared: shared)
    }

    /// `count` titles from `stems` × `subjects`, numbered `prefix`0, `prefix`1, …
    static func library(
        _ prefix: String, _ count: Int, stems: [String], subjects: [String], shared: Bool = false,
        spread: Int = 3
    ) -> [Artefact] {
        (0..<count).map { i in
            let stem = stems[i % stems.count]
            let subject = subjects[i % subjects.count]
            return artefact(
                "\(prefix)\(i)", "\(stem) - \(subject)", i * spread % 120, shared: shared)
        }
    }

    static let subjects = [
        "Garden Shed", "Bird Table", "Rain Barrel", "Pond", "Orchard", "Bike Rack", "Choir",
        "Village Fete", "Tool Library", "Footpath", "Allotment", "Bee Hives", "Compost",
        "Reading Group", "Bus Shelter", "Playground",
    ]

    static func suggestion(
        _ mode: Suggestions.Mode, _ artefacts: [Artefact],
        _ groups: [(String, String, [String])]
    ) -> Suggestions {
        let categories = groups.map { name, symbol, keywords in
            Suggestions.Category(
                name: name, symbol: symbol, keywords: mode == .new ? keywords : [],
                urls: artefacts.filter { a in
                    keywords.contains { a.title.range(of: $0, options: .caseInsensitive) != nil }
                }.map(\.url))
        }
        return Suggestions(
            mode: mode, createdAt: Snapshot.date(year: 2030, month: 3, day: 14),
            categories: categories)
    }

    static func kept(_ s: Suggestions, _ artefacts: [Artefact]) -> CategoryConfig {
        var c = CategoryConfig()
        s.apply(to: &c, artefacts: artefacts)
        return c
    }

    static var scenes: [Scene] {
        // New user: 6 of their own, 3 shared, nothing set up. No All yours section, no card.
        let newUser =
            library(
                "N", 6, stems: ["Onboarding Plan", "Q3 Review", "Budget Sketch"],
                subjects: subjects)
            + library("NS", 3, stems: ["Team Handbook"], subjects: subjects, shared: true)

        // Reader: 6 of their own, 40 shared from a few teams.
        let readerShared = library(
            "RS", 40,
            stems: [
                "Status Board", "Migration Tracker", "Runbook", "Weekly Dashboard", "Release Notes",
            ], subjects: subjects, shared: true)
        let reader =
            library("R", 6, stems: ["Notes", "Question Log"], subjects: subjects) + readerShared
        let readerOffer = suggestion(
            .new, reader,
            [
                ("Status boards", "chart.bar", ["Status Board", "Dashboard"]),
                ("Migration", "list.bullet.rectangle", ["Migration"]),
                ("Runbooks", "book", ["Runbook", "Release Notes"]),
            ])

        // Heavy author: 50 of their own, 10 shared, no categories yet.
        let author =
            library(
                "A", 50,
                stems: [
                    "Plan", "Review", "Prototype", "Tracker", "Runbook", "Explainer", "Survey",
                ], subjects: subjects)
            + library("AS", 10, stems: ["Team Dashboard"], subjects: subjects, shared: true)
        let authorOffer = suggestion(
            .new, author,
            [
                ("Plans", "map", ["Plan"]), ("Reviews", "doc.text", ["Review", "Survey"]),
                ("Prototypes", "paintpalette", ["Prototype"]),
                ("Trackers", "list.bullet.rectangle", ["Tracker"]),
                ("Runbooks", "book", ["Runbook"]),
            ])

        // Large library: 110 of their own, 58 shared, nine categories, some leftovers.
        let stems = [
            "Build Tracker", "Strategy", "Client Snapshot", "Data Model", "Campaign", "AI Probe",
            "Kit Mockup", "Systems Register", "Chart", "Field Notes", "Misc Page",
        ]
        let large =
            library("L", 110, stems: stems, subjects: subjects)
            + library(
                "LS", 58, stems: ["Status Board", "Strategy", "Campaign", "Handover"],
                subjects: subjects, shared: true)
        let rules: [CategoryConfig.Rule] = [
            .init(category: "Build Trackers", keywords: ["Build Tracker"], symbol: "hammer"),
            .init(category: "Strategy", keywords: ["Strategy"], symbol: "map"),
            .init(category: "Clients", keywords: ["Client"], symbol: "person.2"),
            .init(category: "Data", keywords: ["Data Model", "Chart"], symbol: "tablecells"),
            .init(category: "Marketing", keywords: ["Campaign"], symbol: "megaphone"),
            .init(category: "AI", keywords: ["AI Probe"], symbol: "sparkles"),
            .init(category: "Design kit", keywords: ["Kit"], symbol: "paintpalette"),
            .init(category: "Systems", keywords: ["Systems"], symbol: "building.columns"),
            .init(category: "Status", keywords: ["Status Board"], symbol: "chart.bar"),
        ]
        let largeSort = suggestion(
            .sort, large.filter { $0.title.hasPrefix("Field Notes") },
            [
                ("Clients", "folder", ["Notes - B", "Notes - P", "Notes - C"]),
                ("Strategy", "folder", ["Notes - O", "Notes - A", "Notes - F", "Notes - R"]),
            ])

        return [
            Scene(name: "persona-1-new", artefacts: newUser, expanded: [Sections.sharedID]),
            Scene(
                name: "persona-2-reader-offer", artefacts: reader, suggestions: readerOffer,
                expanded: []),
            Scene(
                name: "persona-2-reader-kept", artefacts: reader,
                categories: kept(readerOffer, reader),
                expanded: [Sections.categoryID("Status boards")]),
            Scene(
                name: "persona-3-author-offer", artefacts: author, suggestions: authorOffer,
                expanded: []),
            Scene(
                name: "persona-3-author-edit", artefacts: author, suggestions: authorOffer,
                expanded: [], editing: true),
            Scene(
                name: "persona-3-author-kept", artefacts: author,
                categories: kept(authorOffer, author), expanded: [Sections.categoryID("Plans")]),
            Scene(
                name: "persona-4-large-sort", artefacts: large,
                categories: CategoryConfig(rules: rules),
                suggestions: largeSort, expanded: []),
        ]
    }

    /// A store reading the scene's files, set up as the scene describes.
    static func store(for scene: Scene, paths: Paths, now: Date) -> Store {
        let store = Store(paths: paths)
        store.reload()
        store.now = now
        store.expanded = scene.expanded
        store.editingSuggestions = scene.editing
        if scene.editing, let first = scene.suggestions?.categories.last?.name {
            store.chosenSuggestions.remove(first)
        }
        return store
    }

    /// Writes one scene's files into its own invented home, and returns a store for it.
    static func prepared(_ scene: Scene, home: URL, now: Date) -> Store? {
        let paths = Paths(home: home.appendingPathComponent(scene.name))
        try? FileManager.default.removeItem(at: paths.support)
        do {
            try write(scene, to: paths, now: now)
        } catch {
            print("snapshot: \(error.localizedDescription)")
            return nil
        }
        return store(for: scene, paths: paths, now: now)
    }

    static func write(_ scene: Scene, to paths: Paths, now: Date) throws {
        try FileManager.default.createDirectory(
            at: paths.support, withIntermediateDirectories: true)
        let manifest = Manifest(
            syncedAt: now.addingTimeInterval(-3600), source: "snapshot",
            artefacts: scene.artefacts, order: Manifest.openedOrder)
        try manifest.encoded().write(to: paths.manifest(AppConfig()))
        try scene.categories.write(to: paths.categories(AppConfig()))
        try scene.suggestions?.write(to: paths.suggestions)
    }

    /// Writes each scene's files into its own invented home and renders it in light.
    static func render(to dir: URL, home: URL, now: Date) -> Bool {
        var ok = true
        for scene in scenes {
            guard let store = prepared(scene, home: home, now: now) else {
                ok = false
                continue
            }
            ok =
                Snapshot.draw(store, to: dir.appendingPathComponent("\(scene.name).png"), .aqua)
                && ok
        }
        return ok
    }
}
