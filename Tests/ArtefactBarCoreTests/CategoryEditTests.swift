import Foundation
import Testing

@testable import ArtefactBarCore

/// Panel edits of `categories.json` and *Keep* on a suggestion, with each step made to fail.
@Suite struct CategoryEditTests {
    struct Files {
        let dir: URL
        var categories: URL { dir.appendingPathComponent("categories.json") }
        var backup: URL { dir.appendingPathComponent("categories.json.bak") }
        var suggestions: URL { dir.appendingPathComponent("suggestions.json") }
    }

    func files() throws -> Files {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("artefact-bar-edit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = Files(dir: dir)
        try CategoryConfig(rules: [.init(category: "Trackers", keywords: ["Tracker"])])
            .write(to: f.categories)
        try offer.write(to: f.suggestions)
        return f
    }

    let artefacts = [
        Artefact(
            url: "https://claude.ai/artifact/FixtureP1", title: "Pond Plan", updatedOn: nil,
            shared: true),
        Artefact(
            url: "https://claude.ai/artifact/FixtureP2", title: "Hedge Plan", updatedOn: nil,
            shared: true),
    ]

    var offer: Suggestions {
        Suggestions(
            mode: .new, status: .offered, createdAt: Date(timeIntervalSince1970: 1_900_000_000),
            categories: [
                .init(
                    name: "Plans", symbol: "map", keywords: ["Plan"],
                    urls: artefacts.map(\.url))
            ])
    }

    func read(_ url: URL) throws -> CategoryConfig { try CategoryConfig.read(from: url).get() }

    @Test func anEditKeepsABackupAndAnUnchangedEditWritesNothing() throws {
        let f = try files()
        let before = try Data(contentsOf: f.categories)
        #expect(
            try CategoryEdit.apply(at: f.categories, backup: f.backup) {
                $0.setSymbol("book", for: "Trackers")
            }.get())
        #expect(try Data(contentsOf: f.backup) == before)
        let afterFirst = try Data(contentsOf: f.categories)
        // The same change again writes nothing and keeps the backup that Undo needs.
        #expect(
            try !CategoryEdit.apply(at: f.categories, backup: f.backup) {
                $0.setSymbol("book", for: "Trackers")
            }.get())
        #expect(try Data(contentsOf: f.backup) == before)
        #expect(try Data(contentsOf: f.categories) == afterFirst)
    }

    @Test func aFileThatCantBeReadIsReportedAndLeftAlone() throws {
        let f = try files()
        try Data("{ not json".utf8).write(to: f.categories)
        guard
            case .failure(.read) = CategoryEdit.apply(
                at: f.categories, backup: f.backup, { $0.move("u", to: "X") })
        else {
            Issue.record("expected a read failure")
            return
        }
        #expect(try Data(contentsOf: f.categories) == Data("{ not json".utf8))
    }

    @Test func noBackupMeansNoChange() throws {
        let f = try files()
        let before = try Data(contentsOf: f.categories)
        // A folder (with something in it) where the backup goes can't be replaced by a file.
        try FileManager.default.createDirectory(
            at: f.backup.appendingPathComponent("in-the-way"), withIntermediateDirectories: true)
        try chmod(f.backup, 0o555)
        defer { try? chmod(f.backup, 0o755) }
        guard
            case .failure(.backup) = CategoryEdit.apply(
                at: f.categories, backup: f.backup, { $0.move("u", to: "X") })
        else {
            Issue.record("expected a backup failure")
            return
        }
        #expect(try Data(contentsOf: f.categories) == before)
    }

    func chmod(_ url: URL, _ mode: Int) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    /// *Keep*: if the categories can't be saved, the offer stays as it was, ready to try again.
    @Test func aFailedKeepLeavesTheOfferOffered() throws {
        let f = try files()
        try chmod(f.dir, 0o555)  // nothing can be created or replaced in the folder
        defer { try? chmod(f.dir, 0o755) }
        let result = CategoryEdit.keep(
            offer, only: nil, artefacts: artefacts, categories: f.categories, backup: f.backup,
            suggestions: f.suggestions)
        guard case .failure(.categories) = result else {
            Issue.record("expected the categories write to fail, got \(result)")
            return
        }
        try chmod(f.dir, 0o755)
        #expect(Suggestions.read(from: f.suggestions)?.status == .offered)
        #expect(try read(f.categories).rules.map(\.category) == ["Trackers"])
    }

    /// The categories saved but the suggestion couldn't be marked kept: the error says so, the
    /// offer stays, and keeping again finishes without adding the rules twice.
    @Test func aPartialKeepIsSafeToRetry() throws {
        let f = try files()
        // The suggestions file can't be replaced: a folder stands in its way.
        try FileManager.default.removeItem(at: f.suggestions)
        try FileManager.default.createDirectory(
            at: f.suggestions.appendingPathComponent("in-the-way"),
            withIntermediateDirectories: true)
        let first = CategoryEdit.keep(
            offer, only: nil, artefacts: artefacts, categories: f.categories, backup: f.backup,
            suggestions: f.suggestions)
        guard case .failure(.status(let why)) = first else {
            Issue.record("expected a status failure, got \(first)")
            return
        }
        #expect(!why.isEmpty)
        #expect(CategoryEdit.KeepFailure.status(why).description.contains("Keep again"))
        let once = try read(f.categories)
        #expect(once.rules.map(\.category) == ["Trackers", "Plans"])
        let backupAfterFirst = try Data(contentsOf: f.backup)

        try FileManager.default.removeItem(at: f.suggestions)
        try offer.write(to: f.suggestions)
        let second = CategoryEdit.keep(
            offer, only: nil, artefacts: artefacts, categories: f.categories, backup: f.backup,
            suggestions: f.suggestions)
        #expect((try? second.get()) != nil)
        #expect(try read(f.categories) == once)
        // Undo still goes back to before the first keep.
        #expect(try Data(contentsOf: f.backup) == backupAfterFirst)
        #expect(Suggestions.read(from: f.suggestions)?.status == .kept)
    }

    @Test func sectionNamesCantBeNewCategoryNames() {
        for name in ["Recent", "pinned", " Shared with me ", "Hidden", "Older", "All yours", ""] {
            #expect(CategoryEdit.problem(withName: name) != nil, "\(name)")
        }
        #expect(CategoryEdit.problem(withName: "Garden") == nil)
    }

    /// A categories file that already uses a section's name still works, and every section,
    /// fold and row identity stays distinct.
    @Test func aCategoryNamedLikeASectionKeepsItsOwnIdentity() throws {
        let config = CategoryConfig(
            rules: [
                .init(category: "Recent", keywords: ["Seed"]),
                .init(category: "Hidden", keywords: ["Compost"]),
                .init(category: "Shared with me", keywords: ["Pond"]),
            ], hidden: ["https://claude.ai/artifact/FixtureH"])
        let c = try Categoriser.make(config).get()
        let artefacts = [
            Artefact(
                url: "https://claude.ai/artifact/FixtureA", title: "Seed Catalogue",
                updatedOn: Day(year: 2030, month: 3, day: 13), pinned: true),
            Artefact(
                url: "https://claude.ai/artifact/FixtureB", title: "Compost Notes",
                updatedOn: Day(year: 2030, month: 3, day: 12)),
            Artefact(
                url: "https://claude.ai/artifact/FixtureH", title: "Hidden Thing",
                updatedOn: Day(year: 2030, month: 3, day: 11)),
            Artefact(
                url: "https://claude.ai/artifact/FixtureS", title: "Pond Survey", updatedOn: nil,
                shared: true),
            Artefact(
                url: "https://claude.ai/artifact/FixtureT", title: "Tide Table", updatedOn: nil,
                shared: true),
        ]
        let sections = Sections.build(artefacts, categoriser: c, recentCount: 3)
        let titles = sections.map(\.title)
        #expect(titles.filter { $0 == "Recent" }.count == 2)
        let ids = sections.map(\.id)
        #expect(Set(ids).count == ids.count, "\(ids)")
        #expect(ids.contains("section:recent") && ids.contains(Sections.categoryID("Recent")))
        #expect(
            ids.contains(Sections.sharedID) && ids.contains(Sections.categoryID("Shared with me")))
        // Row identities (section id + URL) are distinct too.
        let rows = sections.flatMap { s in s.artefacts.map { s.id + "|" + $0.url } }
        #expect(Set(rows).count == rows.count)
    }
}

extension CategoryEditTests {
    /// The backup can be made but the categories can't be replaced: reported as a save failure.
    @Test func aWriteThatFailsIsReported() throws {
        let f = try files()
        let elsewhere = try files()
        try chmod(f.dir, 0o555)
        defer { try? chmod(f.dir, 0o755) }
        let result = CategoryEdit.apply(at: f.categories, backup: elsewhere.backup) {
            $0.move("u", to: "X")
        }
        guard case .failure(let failure) = result, case .write = failure else {
            Issue.record("expected a write failure, got \(result)")
            return
        }
        #expect(failure.description.hasPrefix("Couldn't save categories"))
        #expect(CategoryEdit.Failure.backup("x").description.contains("nothing changed"))
        #expect(CategoryEdit.Failure.read("bad file").description == "bad file")
        #expect(
            CategoryEdit.KeepFailure.categories(.read("bad file")).description == "bad file")
    }
}
