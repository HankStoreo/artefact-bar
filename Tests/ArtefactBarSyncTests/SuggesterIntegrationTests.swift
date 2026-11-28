import ArtefactBarCore
import Foundation
import Testing

@testable import ArtefactBarSync

/// Tier (c): a fixed-case eval of the category suggestion against the real
/// `claude` CLI. Never part of `make check`: it needs a signed-in Claude Code, uses one short
/// session per case, and its replies vary. Run it with `make test-integration`, which sets
/// ARTEFACT_BAR_INTEGRATION=1. It checks properties of the reply, not exact names.
@Suite(
    .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["ARTEFACT_BAR_INTEGRATION"] == "1"))
struct SuggesterIntegrationTests {
    /// An invented library: titles grouped into clusters that a good suggestion keeps together.
    struct Case: CustomTestStringConvertible, Sendable {
        let name: String
        let clusters: [[String]]
        let loose: [String]
        let sharedEvery: Int  // every nth artefact is shared with you; 0 for none

        var testDescription: String { name }
    }

    static let cases = [
        Case(
            name: "household",
            clusters: [
                [
                    "Build Tracker - Garden Shed", "Build Tracker - Bird Table",
                    "Build Tracker - Greenhouse", "Build Tracker - Fence Panels",
                    "Build Tracker - Pergola", "Build Tracker - Compost Bay",
                ],
                [
                    "Recipe Cards - Soups", "Recipe Cards - Bread", "Weeknight Dinner Planner",
                    "Recipe Cards - Puddings", "Batch Cooking Calculator",
                ],
                [
                    "Vegetable Bed Rotation 2031", "Allotment Planting Calendar",
                    "Pond Survey Results", "Orchard Pruning Guide", "Seed Catalogue Shortlist",
                ],
            ],
            loose: [
                "Lake District Itinerary", "Coastal Walk Route Map", "Packing List - Camping",
                "Bike Rack Mockup", "Family Quiz Night", "Library Book Tracker",
                "Board Game Score Sheet", "Boiler Service Log",
            ],
            sharedEvery: 0),
        Case(
            name: "office",
            clusters: [
                [
                    "Weekly Report - Week 1", "Weekly Report - Week 2", "Weekly Report - Week 3",
                    "Weekly Report - Week 4", "Weekly Report - Week 5", "Weekly Report - Week 6",
                ],
                [
                    "Pricing Calculator - Starter", "Pricing Calculator - Team",
                    "Pricing Model Comparison", "Discount Approval Matrix", "Quote Builder",
                ],
                [
                    "Onboarding Guide - First Week", "Onboarding Guide - Tools",
                    "Onboarding Checklist", "Team Handbook Draft", "New Starter FAQ",
                ],
            ],
            loose: [
                "Office Move Floor Plan", "Quarterly Offsite Agenda", "Desk Booking Mockup",
                "Survey Results Dashboard", "Hiring Pipeline Board", "Brand Colour Palette",
                "Meeting Cost Estimator",
            ],
            sharedEvery: 0),
        Case(
            name: "mostly shared",
            clusters: [
                [
                    "Reading List - Spring", "Reading List - Summer", "Reading List - Autumn",
                    "Book Club Notes - March", "Book Club Notes - April",
                ],
                [
                    "Training Plan - 10k", "Training Plan - Half Marathon",
                    "Running Pace Calculator",
                    "Stretching Routine", "Race Day Checklist",
                ],
            ],
            loose: [
                "Street Party Rota", "Village Fete Poster", "Allotment Waiting List",
                "Choir Rehearsal Schedule", "Car Share Planner", "Litter Pick Map",
                "Community Fridge Log", "Repair Cafe Sign-up", "Bus Timetable Summary",
                "Tool Library Catalogue", "Swap Shop Inventory", "Bat Walk Route",
            ],
            sharedEvery: 2),
    ]

    static func library(_ c: Case) -> [Artefact] {
        (c.clusters.flatMap { $0 } + c.loose).enumerated().map { i, title in
            let shared = c.sharedEvery > 0 && i % c.sharedEvery == 1
            return Artefact(
                url: "https://claude.ai/artifact/FixtureEval\(i)", title: title,
                updatedOn: shared ? nil : Day(year: 2030, month: 3, day: 1 + i % 28),
                shared: shared)
        }
    }

    @Test(arguments: cases)
    func suggestionHoldsUp(_ c: Case) throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("artefact-bar-eval-\(UUID().uuidString)")
        let home0 = FileManager.default.homeDirectoryForCurrentUser
        let claude = try #require(
            TerminalSession.findClaude(home: home0, configured: nil),
            "tier (c) needs Claude Code installed and signed in")
        let paths = Paths(home: home)
        let config = AppConfig()
        let library = Self.library(c)
        let manifest = Manifest(syncedAt: Date(), source: "eval", artefacts: library)
        try FileManager.default.createDirectory(
            at: paths.manifest(config).deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try manifest.encoded().write(to: paths.manifest(config))
        try CategoryConfig().write(to: paths.categories(config))

        let started = Date()
        let suggester = Suggester(
            paths: paths, config: config, asker: PrintSession(claude: claude, model: nil))
        let (ok, message) = suggester.run(.new, in: tempHome())
        let seconds = Int(Date().timeIntervalSince(started))
        try #require(ok, "\(c.name): \(message)")
        let s = try #require(Suggestions.read(from: paths.suggestions))

        let placed = s.categories.flatMap(\.urls)
        let urls = Set(library.map(\.url))
        let fraction = Double(Set(placed).count) / Double(library.count)
        print(
            "eval \(c.name): \(s.categories.count) categories \(s.categories.map(\.name)), "
                + "\(Set(placed).count)/\(library.count) placed, \(seconds) s, claude "
                + (TerminalSession.version(of: claude) ?? "unknown"))

        #expect((3...Suggestions.maxCategories).contains(s.categories.count), "\(c.name)")
        #expect(placed.count == Set(placed).count, "\(c.name): an artefact placed twice")
        #expect(Set(placed).isSubset(of: urls), "\(c.name): an unknown artefact placed")
        #expect(fraction >= 0.6, "\(c.name): only \(Int(fraction * 100))% placed")
        let names = s.categories.map { $0.name.lowercased() }
        #expect(names.count == Set(names).count, "\(c.name): duplicate names")
        for category in s.categories {
            #expect(category.name.count <= Suggestions.maxNameLength, "\(category.name)")
            #expect(Suggestions.symbols.contains(category.symbol), "\(category.symbol)")
        }
        // Each cluster lands mostly in one category: at most one member elsewhere or unplaced.
        let home1 = Dictionary(
            s.categories.flatMap { cat in cat.urls.map { ($0, cat.name) } },
            uniquingKeysWith: { a, _ in a })
        let byTitle = Dictionary(uniqueKeysWithValues: library.map { ($0.title, $0.url) })
        for cluster in c.clusters {
            let homes = cluster.compactMap { byTitle[$0].flatMap { home1[$0] } }
            let top = Dictionary(grouping: homes, by: { $0 }).values.map(\.count).max() ?? 0
            #expect(top >= cluster.count - 1, "\(c.name): \(cluster[0]) split across \(homes)")
        }
    }
}
