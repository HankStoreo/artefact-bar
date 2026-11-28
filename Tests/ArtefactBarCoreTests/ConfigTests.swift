import Foundation
import Testing

@testable import ArtefactBarCore

@Suite struct ConfigTests {
    let home = URL(fileURLWithPath: "/tmp/fixture-home")

    @Test func defaultsWhenEmpty() throws {
        let c = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        #expect(c == AppConfig())
        #expect(
            c.staleAfterHours == 72 && c.recentCount == 10 && c.sync.scope == "all"
                && c.olderAfterDays == 14 && c.profile == "auto")
    }

    @Test func pathsDefaultUnderApplicationSupportAndExpandTilde() throws {
        let p = Paths(home: home)
        #expect(
            p.manifest(AppConfig()).path
                == "/tmp/fixture-home/Library/Application Support/artefact-bar/artefacts.json")
        let c = try JSONDecoder().decode(
            AppConfig.self,
            from: Data(
                #"{"manifest_path": "~/Elsewhere/a.json", "sync": {"timeout_seconds": 60}}"#.utf8))
        #expect(p.manifest(c).path == "/tmp/fixture-home/Elsewhere/a.json")
        #expect(c.sync.timeoutSeconds == 60)
        #expect(p.workDir(c).lastPathComponent == "sync")
        let own = [p.opens, p.pins, p.seen, p.suggestions, p.syncStatus, p.suggestionStatus]
        #expect(own.allSatisfy { $0.deletingLastPathComponent() == p.support })
        #expect(Set(own.map(\.lastPathComponent)).count == own.count)
    }
}
