import Foundation
import Testing

@testable import ArtefactBarCore

@Suite struct SectionsTests {
    func build(_ query: String = "", recent: Int = 3) -> [Section] {
        Sections.build(Fx.artefacts, categoriser: Fx.categoriser, query: query, recentCount: recent)
    }

    @Test func pinnedSortsAlphabetically() {
        let pinned = build().first { $0.kind == .pinned }
        #expect(
            pinned?.artefacts.map(\.title) == [
                "Allotment Strategy 2031", "Build Tracker - Bird Table", "Zebra Crossing Survey",
            ])
    }

    @Test func recentIsNewestFirstWithAlphabeticalTies() {
        let recent = build().first { $0.kind == .recent }
        #expect(
            recent?.artefacts.map(\.title) == [
                "Build Tracker - Garden Shed", "Zebra Crossing Survey", "Allotment Strategy 2031",
            ])
    }

    @Test func categoriesAreAlphabeticalThenUncategorised() {
        let names = build().compactMap { s -> String? in
            if case .category(let n) = s.kind { return n } else { return nil }
        }
        #expect(names == ["Build Trackers", "Prototypes", "Strategy", "Uncategorised"])
    }

    @Test func titlesAreAlphabeticalWithinEachCategory() {
        let categories = build().filter {
            if case .category = $0.kind { return true } else { return false }
        }
        #expect(!categories.isEmpty)
        for s in categories {
            let titles = s.artefacts.map(\.title)
            #expect(
                titles
                    == titles.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        }
    }

    /// Two shared artefacts (one placed in a category by hand), one hidden, and older ones.
    func mixed(
        query: String = "", opened: Bool = false, olderAfterDays: Int = 30
    ) -> [Section] {
        let shared = [
            Artefact(
                url: "https://claude.ai/artifact/FixtureS1", title: "Pond Survey", updatedOn: nil,
                shared: true),
            Artefact(
                url: "https://claude.ai/artifact/FixtureS2", title: "Hedge Strategy",
                updatedOn: nil, shared: true),
        ]
        var config = Fx.categories
        config.move("https://claude.ai/artifact/FixtureS2", to: "Strategy")
        config.setHidden("https://claude.ai/artifact/Fixture05", true)
        guard case .success(let c) = Categoriser.make(config) else { return [] }
        return Sections.build(
            Fx.artefacts + shared, categoriser: c, query: query, recentCount: 3,
            orderedByOpening: opened, today: Fx.today, olderAfterDays: olderAfterDays)
    }

    func titles(_ sections: [Section], _ kind: Section.Kind) -> [String]? {
        sections.first { $0.kind == kind }?.artefacts.map(\.title)
    }

    @Test func sharedArtefactsHaveTheirOwnSectionAndStayOutOfRecent() {
        let s = mixed()
        // Placed in a category (here by hand), a shared artefact leaves Shared with me.
        #expect(titles(s, .shared) == ["Pond Survey"])
        #expect(titles(s, .recent)?.contains("Pond Survey") == false)
        #expect(titles(s, .category("Uncategorised"))?.contains("Pond Survey") == false)
        // Placed by hand, a shared artefact shows in that category.
        #expect(titles(s, .category("Strategy"))?.contains("Hedge Strategy") == true)
        #expect(s.last?.kind == .hidden)
    }

    @Test func hiddenArtefactsShowOnlyUnderHidden() {
        let s = mixed()
        #expect(titles(s, .hidden) == ["Recipe Cards"])
        #expect(titles(s, .recent)?.contains("Recipe Cards") == false)
        #expect(titles(s, .category("Uncategorised"))?.contains("Recipe Cards") != true)
        #expect(mixed(query: "recipe").map(\.kind) == [.hidden])
    }

    @Test func oldArtefactsFoldIntoOlderUnlessSearching() {
        let strategy = mixed().first { $0.kind == .category("Strategy") }
        #expect(strategy?.older.map(\.title) == ["Roadmap for the Pond"])
        #expect(strategy?.total == 3)
        let searching = mixed(query: "pond").first { $0.kind == .category("Strategy") }
        #expect(searching?.older.isEmpty == true)
        #expect(mixed(olderAfterDays: 0).allSatisfy { $0.older.isEmpty })
    }

    @Test func recentFollowsTheManifestWhenItIsInOpeningOrder() {
        #expect(
            titles(mixed(opened: true), .recent) == [
                "Build Tracker - Garden Shed", "Build Tracker - Bird Table",
                "Allotment Strategy 2031",
            ])
    }

    @Test func categoryEditsWriteAndReadBack() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("artefact-bar-tests-\(UUID().uuidString)/categories.json")
        var c = Fx.categories
        c.move("https://claude.ai/artifact/Fixture01", to: "Strategy")
        c.setHidden("https://claude.ai/artifact/Fixture02", true)
        try c.write(to: url)
        var back = try CategoryConfig.read(from: url).get()
        // The app writes the v2 schema; everything else reads back as it was.
        #expect(back.schema == CategoryConfig.schemaV2)
        c.schema = CategoryConfig.schemaV2
        #expect(back == c)
        back.move("https://claude.ai/artifact/Fixture01", to: nil)
        back.setHidden("https://claude.ai/artifact/Fixture02", false)
        #expect(
            back.overrides["https://claude.ai/artifact/Fixture01"] == nil && back.hidden.isEmpty)
        #expect(Fx.categoriser.names == ["Build Trackers", "Prototypes", "Strategy"])
    }

    @Test func labelsForAnUndatedArtefact() {
        #expect(Labels.updated(nil, today: Fx.today) == "shared")
        #expect(!Labels.isNew(nil, today: Fx.today))
    }

    @Test func pinnedArtefactsAlsoAppearInTheirCategory() {
        let strategy = build().first { $0.kind == .category("Strategy") }
        #expect(
            strategy?.artefacts.map(\.title) == ["Allotment Strategy 2031", "Roadmap for the Pond"])
        #expect(strategy?.symbol == "map")
        #expect(strategy?.id == "category:Strategy")
    }

    @Test func searchFiltersEverySectionAndDropsEmptyOnes() {
        let sections = build("build TRACKER bird")
        #expect(sections.map(\.title) == ["Pinned", "Recent", "Build Trackers"])
        #expect(sections.allSatisfy { $0.artefacts.map(\.title) == ["Build Tracker - Bird Table"] })
        #expect(build("nothing matches this").isEmpty)
    }

    @Test func searchIgnoresAccents() {
        let a = Fx.a("99", "Café Plans", "2030-01-01")
        #expect(Sections.matches(a, "cafe"))
    }

    @Test func overrideBeatsRules() {
        let mock = Fx.artefacts[6]
        #expect(Fx.categoriser.category(for: mock) == "Prototypes")
    }

    @Test func badPatternIsReported() {
        let config = CategoryConfig(rules: [.init(category: "Broken", match: "(unclosed")])
        guard case .failure(.badPattern(let c, _)) = Categoriser.make(config) else {
            Issue.record("expected bad pattern")
            return
        }
        #expect(c == "Broken")
    }

    @Test func categoryConfigDecodesWithDefaults() throws {
        let c = try CategoryConfig.decode(
            Data(#"{"rules": [{"category": "A", "match": "^a"}]}"#.utf8)
        ).get()
        #expect(c.overrides.isEmpty && c.rules.first?.symbol == nil)
        guard case .failure(.unreadable) = CategoryConfig.decode(Data("[]".utf8)) else {
            Issue.record("expected unreadable")
            return
        }
    }
}

@Suite struct LabelsTests {
    @Test(arguments: [
        ("2030-03-14", "today"), ("2030-03-13", "yesterday"), ("2030-03-11", "3d ago"),
        ("2030-03-01", "13d ago"), ("2030-02-28", "2w ago"), ("2030-01-11", "8w ago"),
        ("2029-12-25", "25-Dec-29"), ("2030-03-15", "today"),
    ])
    func updatedLabelsAreByDay(day: String, label: String) {
        #expect(Labels.updated(Fx.day(day), today: Fx.today) == label)
    }

    @Test func newMarkIsTodayOnly() {
        #expect(Labels.isNew(Fx.day("2030-03-14"), today: Fx.today))
        #expect(!Labels.isNew(Fx.day("2030-03-13"), today: Fx.today))
    }

    @Test func syncAge() {
        let now = Fx.now
        #expect(Labels.age(since: now, now: now) == "just now")
        #expect(Labels.age(since: now.addingTimeInterval(-720), now: now) == "12 min ago")
        #expect(Labels.age(since: now.addingTimeInterval(-3 * 3600), now: now) == "3h ago")
        #expect(Labels.age(since: now.addingTimeInterval(-50 * 3600), now: now) == "2d ago")
    }

    @Test func freshnessFollowsTheThreshold() {
        let m = Manifest(
            syncedAt: Fx.now.addingTimeInterval(-80 * 3600), source: "hand", artefacts: [])
        #expect(
            Freshness.of(.success(m), now: Fx.now, staleAfterHours: 72) == .stale(age: "3d ago"))
        #expect(Freshness.of(.success(m), now: Fx.now, staleAfterHours: 96) == .fresh)
        #expect(Freshness.of(.failure(.missing), now: Fx.now, staleAfterHours: 72) == .missing)
        #expect(
            Freshness.of(.failure(.unreadable("x")), now: Fx.now, staleAfterHours: 72)
                .needsAttention)
    }

    @Test func dayParsingAndArithmetic() {
        #expect(Day("2030-02-29") == nil)
        #expect(Day("2028-02-29") != nil)
        #expect(Day("30-03-14") == nil)
        #expect(Fx.day("2029-12-31").days(to: Fx.day("2030-01-01")) == 1)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? utc.timeZone
        #expect(Day(Fx.now, calendar: utc) == Fx.today)
    }
}
