import ArtefactBarCore
import Foundation
import Testing

@testable import ArtefactBarSync

/// A gate a fake session waits at, so a test can hold a job mid-run.
final class Gate: @unchecked Sendable {
    private let entered = DispatchSemaphore(value: 0)
    private let open = DispatchSemaphore(value: 0)

    func wait() {
        entered.signal()
        open.wait()
    }

    /// Blocks until the job reaches the gate; false after `timeout` seconds.
    func reached(timeout: Double = 10) -> Bool {
        entered.wait(timeout: .now() + timeout) == .success
    }

    func release() { open.signal() }
}

/// Runs `body` on another thread and lets the test wait for its result.
final class Background<T: Sendable>: @unchecked Sendable {
    private let done = DispatchSemaphore(value: 0)
    private var value: T?

    init(_ body: @escaping @Sendable () -> T) {
        Thread.detachNewThread { [self] in
            value = body()
            done.signal()
        }
    }

    func result(timeout: Double = 20) -> T? {
        done.wait(timeout: .now() + timeout) == .success ? value : nil
    }
}

@Suite struct JobTests {
    let listing = """
        1 artifacts, published by you or shared with you (your own first):
        - (mine, web page, not a Doc) Seed Catalogue — https://claude.ai/artifact/FixtureA — updated 2030-03-13
        """

    func job(
        _ paths: Paths, session: FakeSession, asker: any ClaudeAsker = FakeAsker(.success("{}")),
        claude: String? = "2.0.1", now: Date = Date()
    ) -> Job {
        let config = AppConfig()
        return Job(
            paths: paths, config: config,
            syncer: Syncer(
                paths: paths, config: config, session: session, now: { now },
                claudeVersion: claude),
            suggester: Suggester(paths: paths, config: config, asker: asker, now: { now }),
            now: { now })
    }

    /// While one job runs, a second is turned away without writing anything, and the first
    /// finishes normally: no deadlock, no overwritten result, no shared files.
    @Test func aSecondJobIsTurnedAwayWhileOneRuns() throws {
        let paths = Paths(home: tempHome())
        let gate = Gate()
        let first = job(
            paths, session: FakeSession(listing: listing, each: { _, _ in gate.wait() }))
        let running = Background { first.run(.sync) }
        try #require(gate.reached())

        let second = FakeSession(listing: listing)
        #expect(job(paths, session: second).run(.sync) == .busy)
        #expect(job(paths, session: second).run(.suggest(.new)) == .busy)
        #expect(second.requests.isEmpty)
        #expect(SyncStatus.read(from: paths.syncStatus) == nil)
        #expect(SuggestionStatus.read(from: paths.suggestionStatus) == nil)
        #expect(Job.Outcome.busy.exitCode == 75)
        #expect(Job.Outcome.busy.message == "Another sync is already running")
        #expect(Job.Outcome.lockFailed("why").message == "why")
        #expect(Job.Outcome.ran(ok: false, message: "m").message == "m")

        gate.release()
        let result = try #require(running.result())
        #expect(result == .ran(ok: true, message: "Synced 1 artefacts"))
        #expect(SyncStatus.read(from: paths.syncStatus)?.ok == true)
    }

    @Test func aLockThatCantBeUsedIsReportedNotIgnored() throws {
        let paths = Paths(home: tempHome())
        let j = job(paths, session: FakeSession(listing: listing))
        // A folder where the lock file should be: the lock can't be opened at all.
        try FileManager.default.createDirectory(at: j.lockFile, withIntermediateDirectories: true)
        guard case .lockFailed(let why) = j.run(.sync) else {
            Issue.record("expected a lock failure")
            return
        }
        #expect(why.contains("Couldn't take the sync lock"))
        #expect(SyncStatus.read(from: paths.syncStatus)?.ok == false)
        #expect(!FileManager.default.fileExists(atPath: paths.manifest(AppConfig()).path))
    }

    /// Two jobs in a row each get a run folder of their own; only the newest few are kept.
    @Test func jobsNeverShareFiles() throws {
        let paths = Paths(home: tempHome())
        let session = FakeSession(listing: listing)
        for _ in 0..<(Job.keptRuns + 2) {
            #expect(job(paths, session: session).run(.sync).exitCode == 0)
        }
        let dirs = session.requests.map(\.runDir)
        #expect(Set(dirs).count == dirs.count)
        let runs = paths.workDir(AppConfig()).appendingPathComponent("runs")
        let kept = try FileManager.default.contentsOfDirectory(atPath: runs.path)
        #expect(kept.count == Job.keptRuns)
    }

    /// A suggestion's result is kept apart: it can't hide a failed sync, and it never counts as
    /// a good sync for the CLI version history.
    @Test func suggestionsDontTouchTheSyncStatus() throws {
        let paths = Paths(home: tempHome())
        let t0 = Date(timeIntervalSince1970: 1_900_000_000)
        let failed = job(paths, session: FakeSession(listing: "garbled"), claude: "2.1.0", now: t0)
            .run(.sync)
        #expect(failed.exitCode == 1)
        let before = try #require(SyncStatus.read(from: paths.syncStatus))
        // A manifest to suggest from, then a successful explicit suggestion on a newer CLI.
        let artefacts = (0..<3).map {
            Artefact(
                url: "https://claude.ai/artifact/Fixture\($0)", title: "Plan \($0)",
                updatedOn: Day(year: 2030, month: 3, day: 1))
        }
        try Manifest(syncedAt: t0, source: "hand", artefacts: artefacts).encoded()
            .write(to: paths.manifest(AppConfig()))
        let reply =
            #"{"categories":[{"name":"Plans","symbol":"map","keywords":["Plan"],"covers":[0,1,2]}]}"#
        let suggested = job(
            paths, session: FakeSession(), asker: FakeAsker(.success(reply)), claude: "2.2.0",
            now: t0.addingTimeInterval(60)
        ).run(.suggest(.new))
        #expect(suggested == .ran(ok: true, message: "1 categories suggested"))
        #expect(SyncStatus.read(from: paths.syncStatus) == before)
        #expect(before.lastGoodClaudeVersion == nil && !before.ok)
        let s = try #require(SuggestionStatus.read(from: paths.suggestionStatus))
        #expect(s.ok && s.mode == "new")
    }

    /// The automatic suggestion after a good sync runs under the same lock and records apart;
    /// its failure leaves the sync's success in place.
    @Test func anAutomaticSuggestionFailureKeepsTheSyncResult() throws {
        let paths = Paths(home: tempHome())
        let rows = (0..<Suggestions.threshold).map { mine("S\($0)", "Plan \($0)") }
        let result = job(
            paths, session: FakeSession(listing: page(rows)),
            asker: FakeAsker(.failure(AskFailure("timed out")))
        ).run(.sync)
        #expect(result.exitCode == 0)
        #expect(SyncStatus.read(from: paths.syncStatus)?.ok == true)
        let s = try #require(SuggestionStatus.read(from: paths.suggestionStatus))
        #expect(!s.ok && s.message == "timed out")
    }

    @Test func aJobOnTheRealClockRecordsNow() {
        let paths = Paths(home: tempHome())
        let config = AppConfig()
        let session = FakeSession(listing: listing)
        let j = Job(
            paths: paths, config: config,
            syncer: Syncer(paths: paths, config: config, session: session),
            suggester: Suggester(paths: paths, config: config, asker: FakeAsker(.success("{}"))))
        let before = Date()
        #expect(j.run(.sync).exitCode == 0)
        #expect(
            (SyncStatus.read(from: paths.syncStatus)?.attemptedAt ?? .distantPast)
                >= before.addingTimeInterval(-1))
    }

    @Test func anOlderResultNeverReplacesANewerOne() {
        let url = tempHome().appendingPathComponent("sync-status.json")
        let newer = SyncStatus(
            attemptedAt: Date(timeIntervalSince1970: 200), ok: true, message: "new")
        let older = SyncStatus(
            attemptedAt: Date(timeIntervalSince1970: 100), ok: false, message: "old")
        SyncStatus.record(newer, claude: "2.0.1", at: url)
        #expect(SyncStatus.record(older, claude: "2.0.1", at: url).message == "new")
        #expect(SyncStatus.read(from: url)?.message == "new")

        let surl = url.deletingLastPathComponent().appendingPathComponent("suggestion-status.json")
        SuggestionStatus(
            attemptedAt: Date(timeIntervalSince1970: 200), ok: true, message: "n", mode: "new"
        )
        .record(at: surl)
        SuggestionStatus(
            attemptedAt: Date(timeIntervalSince1970: 100), ok: false, message: "o", mode: "new"
        )
        .record(at: surl)
        #expect(SuggestionStatus.read(from: surl)?.message == "n")
    }

    /// Statuses written before this version still read.
    @Test func oldStatusFilesStillRead() throws {
        let url = tempHome().appendingPathComponent("sync-status.json")
        try Data(
            #"{"attempted_at":"2030-03-14T10:00:00Z","ok":true,"message":"Synced 3 artefacts"}"#
                .utf8
        ).write(to: url)
        let s = try #require(SyncStatus.read(from: url))
        #expect(s.ok && s.scope == nil && s.claudeVersion == nil)
    }
}
