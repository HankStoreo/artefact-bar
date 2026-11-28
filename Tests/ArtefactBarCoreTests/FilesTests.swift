import Foundation
import Testing

@testable import ArtefactBarCore

/// Reading config, categories and status from disk, and the messages people see when that fails.
@Suite struct FilesTests {
    func temp(_ name: String, _ text: String? = nil) throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
            "artefact-bar-files-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        if let text { try text.write(to: url, atomically: true, encoding: .utf8) }
        return url
    }

    @Test func missingFilesGiveDefaults() throws {
        #expect(try CategoryConfig.read(from: temp("categories.json")).get() == CategoryConfig())
        #expect(try AppConfig.read(from: temp("config.json")).get() == AppConfig())
        #expect(SyncStatus.read(from: try temp("sync-status.json")) == nil)
    }

    @Test func filesOnDiskAreRead() throws {
        let rules = #"{"rules": [{"category": "Notes", "match": "notes", "symbol": "note"}]}"#
        let c = try CategoryConfig.read(from: temp("categories.json", rules)).get()
        #expect(c.rules.first?.symbol == "note")
        let config = try AppConfig.read(from: temp("config.json", #"{"recent_count": 4}"#)).get()
        #expect(config.recentCount == 4)
        let manifest = Manifest(syncedAt: Fx.now, source: "hand", artefacts: Fx.artefacts)
        let url = try temp("artefacts.json")
        try manifest.encoded().write(to: url)
        #expect(try Manifest.read(from: url).get() == manifest)
    }

    @Test func statusRoundTrips() throws {
        let url = try temp("sync-status.json")
        let s = SyncStatus(attemptedAt: Fx.now, ok: false, message: "Claude Code didn't finish")
        s.write(to: url)
        #expect(SyncStatus.read(from: url) == s)
    }

    /// The CLI version and the last good one round-trip; a file written before they existed
    /// still reads, and its last good sync carries forward.
    @Test func statusCarriesTheClaudeVersion() throws {
        let url = try temp("sync-status.json")
        try Data(#"{"attempted_at":"2030-03-14T12:00:00Z","ok":true,"message":"Synced"}"#.utf8)
            .write(to: url)
        let old = try #require(SyncStatus.read(from: url))
        #expect(old.claudeVersion == nil && old.claudeChange == nil)
        let failed = SyncStatus(attemptedAt: Fx.now, ok: false, message: "Timed out.")
            .stamped(claude: "2.1.0", previous: old)
        #expect(failed.lastGoodClaudeVersion == nil && failed.message == "Timed out.")
        let earlier = SyncStatus(
            attemptedAt: Fx.now, ok: true, message: "Synced", claudeVersion: "2.0.1")
        let carried = failed.stamped(claude: "2.1.0", previous: earlier)
        #expect(carried.lastGoodClaudeVersion == "2.0.1" && carried.claudeChange != nil)
        carried.write(to: url)
        #expect(SyncStatus.read(from: url) == carried)
        let unread = SyncStatus(attemptedAt: Fx.now, ok: true, message: "Synced")
            .stamped(claude: nil, previous: carried)
        #expect(unread.lastGoodClaudeVersion == "2.0.1" && unread.claudeChange == nil)
    }

    @Test func brokenFilesSayWhatIsWrong() throws {
        guard
            case .failure(let e) = AppConfig.read(
                from: try temp("config.json", #"{"recent_count": "six"}"#))
        else {
            Issue.record("expected a config error")
            return
        }
        #expect(e.description.contains("config.json") && e.description.contains("recent_count"))
        guard case .failure(let c) = CategoryConfig.read(from: try temp("c.json", "{")) else {
            Issue.record("expected a categories error")
            return
        }
        #expect(c.description.hasPrefix("Categories can't be read"))
        #expect(
            CategoryError.badPattern(category: "A", pattern: "(").description.contains(
                "invalid pattern"))
        guard
            case .failure(let m) = Manifest.decode(
                Data(#"{"schema": "artefact-bar.manifest.v1"}"#.utf8))
        else {
            Issue.record("expected a manifest error")
            return
        }
        #expect(m.description.hasPrefix("Manifest is invalid: missing "))
    }

    @Test func aFolderWhereTheManifestShouldBeIsUnreadable() throws {
        let dir = try temp("artefacts.json")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        #expect(Manifest.read(from: dir) == .failure(.unreadable("can't open artefacts.json")))
    }

    @Test func blankTitlesAreRejected() {
        let json = """
            {"schema": "artefact-bar.manifest.v1", "synced_at": "2030-03-14T09:00:00Z", "source": "hand",
             "artefacts": [{"url": "https://claude.ai/artifact/FixtureA", "title": "  ", "updated_on": "2030-03-13"}]}
            """
        guard case .failure(.invalid(let why)) = Manifest.decode(Data(json.utf8)) else {
            Issue.record("expected invalid")
            return
        }
        #expect(why.hasPrefix("empty title"))
    }

    @Test(arguments: [
        (Manifest.ReadError.missing, "No manifest yet"),
        (.unreadable("not JSON"), "Manifest can't be read: not JSON"),
        (.wrongSchema("x.v9"), "Manifest schema is x.v9, expected artefact-bar.manifest.v2"),
        (.invalid("empty title"), "Manifest is invalid: empty title"),
    ])
    func readErrorMessages(error: Manifest.ReadError, message: String) {
        #expect(error.description == message)
    }

    @Test func listingErrorMessages() {
        #expect(Listing.ParseError.empty.description == "the listing is empty")
        #expect(Listing.ParseError.incomplete.description.contains("more exist"))
        #expect(
            Listing.ParseError.countMismatch(expected: 3, found: 2).description.contains(
                "promises 3"))
        for e: Listing.ParseError in [
            .rowBeforeHeader(1), .unexpectedPage(2), .repeatedPage(3), .duplicateArtefact("u"),
            .wrongScope(4, "mine"), .unrecognisedLine(5, "x"),
        ] {
            #expect(!e.description.isEmpty)
        }
        #expect(Listing.ParseError.unrecognisedLine(4, "x").description.contains("line 4"))
    }

    @Test func pathsExpandHomeAndAbsolutePaths() {
        let p = Paths(home: URL(fileURLWithPath: "/tmp/fixture-home"))
        #expect(p.expand("~").path == "/tmp/fixture-home")
        #expect(p.expand("/var/x.json").path == "/var/x.json")
        #expect(
            p.categories(AppConfig(categoriesPath: "~/c.json")).path == "/tmp/fixture-home/c.json")
        #expect(p.syncStatus.lastPathComponent == "sync-status.json")
        #expect(p.config.lastPathComponent == "config.json")
        #expect(Paths.user.support.lastPathComponent == "artefact-bar")
    }

    @Test func dayDecodingRejectsBadDays() {
        let bad = Data(#"{"url": "https://x", "title": "T", "updated_on": "yesterday"}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Artefact.self, from: bad) }
        #expect(Fx.day("2030-03-14").description == "2030-03-14")
    }
}
