import Foundation
import Testing

@testable import ArtefactBarCore

/// Keywords, the v2 file, managing categories, the no-category panel and
/// rules that reach shared artefacts.
@Suite struct CategoryManagementTests {
    func shared(_ id: String, _ title: String) -> Artefact {
        Artefact(
            url: "https://claude.ai/artifact/FixtureShared\(id)", title: title, updatedOn: nil,
            shared: true)
    }

    func make(_ config: CategoryConfig) -> Categoriser {
        (try? Categoriser.make(config).get()) ?? .none
    }

    @Test func keywordsMatchAsPlainTextIgnoringCase() {
        let c = make(
            CategoryConfig(rules: [.init(category: "Odd", keywords: ["c++ (draft)", "  ", "kiln"])])
        )
        #expect(c.category(for: Fx.a("1", "Notes on C++ (Draft) 2", "2030-03-01")) == "Odd")
        #expect(c.category(for: Fx.a("2", "The Kiln Rota", "2030-03-01")) == "Odd")
        // Regex characters in a keyword are literal: "c+" would match "c" as a regex.
        #expect(c.category(for: Fx.a("3", "C Draft", "2030-03-01")) == Categoriser.uncategorised)
    }

    @Test func aRuleWithNoPatternIsReported() {
        let bad = CategoryConfig(rules: [.init(category: "Empty", keywords: [" "])])
        guard case .failure(.badPattern(let name, _)) = Categoriser.make(bad) else {
            Issue.record("expected a bad pattern")
            return
        }
        #expect(name == "Empty")
    }

    @Test func versionOneFilesReadAndUnknownSchemasDoNot() {
        let v1 = Data(#"{"rules":[{"category":"A","match":"a"}]}"#.utf8)
        #expect((try? CategoryConfig.decode(v1).get())?.rules.first?.match == "a")
        let v9 = Data(#"{"schema":"artefact-bar.categories.v9"}"#.utf8)
        #expect(
            CategoryConfig.decode(v9)
                == .failure(.unreadable("unknown schema artefact-bar.categories.v9")))
        let v2 = Data(#"{"schema":"artefact-bar.categories.v2","symbols":{"A":"book"}}"#.utf8)
        #expect((try? CategoryConfig.decode(v2).get())?.symbols == ["A": "book"])
    }

    @Test func renamingACategoryCarriesItsRulesOverridesAndSymbol() {
        var c = Fx.categories
        c.setSymbol("book", for: "Prototypes")
        c.renameCategory("Prototypes", to: "  Mock-ups ")
        #expect(c.overrides["https://claude.ai/artifact/Fixture07"] == "Mock-ups")
        #expect(c.symbols == ["Mock-ups": "book"])
        c.renameCategory("Build Trackers", to: "Trackers")
        #expect(c.rules.map(\.category) == ["Trackers", "Strategy"])
        // Blank or unchanged names do nothing.
        let before = c
        c.renameCategory("Trackers", to: " ")
        c.renameCategory("Trackers", to: "Trackers")
        #expect(c == before)
    }

    @Test func renamingToAnExistingNameMerges() {
        var c = Fx.categories
        c.renameCategory("Prototypes", to: "Strategy")
        let merged = make(c)
        #expect(merged.names == ["Build Trackers", "Strategy"])
        #expect(merged.category(for: Fx.artefacts[6]) == "Strategy")
    }

    @Test func deletingACategoryHandsItsArtefactsBack() {
        var c = Fx.categories
        c.setSymbol("book", for: "Strategy")
        c.deleteCategory("Strategy")
        c.deleteCategory("Prototypes")
        let after = make(c)
        #expect(after.names == ["Build Trackers"])
        #expect(after.category(for: Fx.artefacts[2]) == Categoriser.uncategorised)
        #expect(after.category(for: Fx.artefacts[6]) == Categoriser.uncategorised)
        #expect(c.symbols.isEmpty)
    }

    @Test func aChosenSymbolBeatsTheRules() {
        var c = Fx.categories
        c.setSymbol("book", for: "Strategy")
        #expect(make(c).symbol(for: "Strategy") == "book")
        #expect(make(c).symbol(for: "Build Trackers") == "hammer")
        #expect(c.categoryNames == ["Build Trackers", "Strategy", "Prototypes"])
        #expect(!c.isEmptyOfCategories && CategoryConfig().isEmptyOfCategories)
    }

    // MARK: No categories

    @Test func onlyPinnedAndRecentStayOpen() {
        #expect(!Section.Kind.pinned.folds && !Section.Kind.recent.folds)
        #expect(Section.Kind.category(Sections.allYoursTitle).folds && Section.Kind.shared.folds)
    }

    func titles(_ sections: [Section]) -> [String] { sections.map(\.title) }

    @Test func noCategoriesAndASmallLibraryShowsNoGroupOfYourOwn() {
        let s = Sections.build(Fx.artefacts, categoriser: .none, recentCount: 10, today: Fx.today)
        #expect(titles(s) == ["Pinned", "Recent"])
    }

    @Test func noCategoriesAndMoreThanRecentShowsAllYours() {
        let s = Sections.build(Fx.artefacts, categoriser: .none, recentCount: 3, today: Fx.today)
        #expect(titles(s) == ["Pinned", "Recent", Sections.allYoursTitle])
        #expect(s.last?.kind == .category(Categoriser.uncategorised))
        // With categories, leftovers are Uncategorised as before.
        let withRules = Sections.build(
            Fx.artefacts + [Fx.a("09", "Loose Page", "2030-03-01")],
            categoriser: Fx.categoriser, recentCount: 10)
        #expect(titles(withRules).contains(Categoriser.uncategorised))
    }

    // MARK: Rules reach shared artefacts

    @Test func rulesPlaceSharedArtefactsUnlessTurnedOff() {
        let extra = [shared("1", "Orchard Strategy"), shared("2", "Fete Leaflet")]
        let on = Sections.build(Fx.artefacts + extra, categoriser: Fx.categoriser)
        #expect(on.first { $0.title == "Strategy" }?.artefacts.contains { $0.shared } == true)
        #expect(on.first { $0.kind == .shared }?.artefacts.map(\.title) == ["Fete Leaflet"])

        let off = Sections.build(
            Fx.artefacts + extra, categoriser: Fx.categoriser, includeShared: false)
        #expect(off.first { $0.title == "Strategy" }?.artefacts.contains { $0.shared } == false)
        #expect(off.first { $0.kind == .shared }?.artefacts.count == 2)
        #expect(Fx.categoriser.placement(for: extra[1], includeShared: true) == nil)
    }

    @Test func configReadsRulesIncludeShared() throws {
        #expect(AppConfig().rulesIncludeShared)
        let off = try JSONDecoder().decode(
            AppConfig.self, from: Data(#"{"rules_include_shared": false}"#.utf8))
        #expect(!off.rulesIncludeShared)
    }
}
