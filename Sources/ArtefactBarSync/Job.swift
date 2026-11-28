import ArtefactBarCore
import Foundation

/// One run of `artefact-bar-sync`, whoever started it: the schedule, the Refresh button, or the
/// footer's suggestion items. The job lock (`sync.lock` in the sync folder) is held for the whole
/// operation: the listing, the automatic suggestion that may follow it, and writing the statuses.
/// Each job works in a folder of its own under `runs/`, so no two jobs share a file.
public struct Job: Sendable {
    public enum Kind: Equatable, Sendable {
        /// A catalogue sync, which may go on to suggest categories once.
        case sync
        /// Only a suggestion: a first set (`new`) or the leftovers (`sort`).
        case suggest(Suggestions.Mode)
    }

    public enum Outcome: Equatable, Sendable {
        /// Another job holds the lock. Nothing was run or written.
        case busy
        /// The lock couldn't be used at all; the reason was recorded.
        case lockFailed(String)
        /// The job ran; `ok` is the catalogue sync's result, or the suggestion's for `.suggest`.
        case ran(ok: Bool, message: String)

        /// The process's exit code: 0, 1, or 75 (`EX_TEMPFAIL`) for busy.
        public var exitCode: Int32 {
            switch self {
            case .busy: Self.busyExitCode
            case .lockFailed: 1
            case .ran(let ok, _): ok ? 0 : 1
            }
        }

        public static let busyExitCode: Int32 = 75

        public var message: String {
            switch self {
            case .busy: "Another sync is already running"
            case .lockFailed(let why): why
            case .ran(_, let message): message
            }
        }
    }

    public let paths: Paths
    public let config: AppConfig
    public let syncer: Syncer
    public let suggester: Suggester
    public let now: @Sendable () -> Date
    /// Run folders kept for diagnosis; older ones are removed.
    static let keptRuns = 5

    public init(
        paths: Paths, config: AppConfig, syncer: Syncer, suggester: Suggester,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.paths = paths
        self.config = config
        self.syncer = syncer
        self.suggester = suggester
        self.now = now
    }

    var workDir: URL { paths.workDir(config) }
    public var lockFile: URL { workDir.appendingPathComponent("sync.lock") }

    public func run(_ kind: Kind) -> Outcome {
        let lock: FileLock
        switch FileLock.acquire(lockFile) {
        case .failure(.busy):
            return .busy
        case .failure(let failure):
            let message = "Couldn't take the sync lock: \(failure)"
            record(kind, ok: false, message: message)
            return .lockFailed(message)
        case .success(let l):
            lock = l
        }
        defer { lock.release() }

        let runDir = makeRunDir()
        switch kind {
        case .sync:
            let status = syncer.run(in: runDir.appendingPathComponent("sync"))
            let recorded = SyncStatus.record(
                status, claude: syncer.claudeVersion, at: paths.syncStatus)
            if status.ok && suggester.isDue {
                let (ok, message) = suggester.run(
                    .new, in: runDir.appendingPathComponent("suggest"))
                record(.suggest(.new), ok: ok, message: message)
            }
            return .ran(ok: status.ok, message: recorded.message)
        case .suggest(let mode):
            let (ok, message) = suggester.run(mode, in: runDir.appendingPathComponent("suggest"))
            record(kind, ok: ok, message: message)
            return .ran(ok: ok, message: message)
        }
    }

    /// Records a result where it belongs: a catalogue sync in `sync-status.json`, a suggestion in
    /// `suggestion-status.json`.
    func record(_ kind: Kind, ok: Bool, message: String) {
        switch kind {
        case .sync:
            SyncStatus.record(
                SyncStatus(attemptedAt: now(), ok: ok, message: message),
                claude: syncer.claudeVersion, at: paths.syncStatus)
        case .suggest(let mode):
            SuggestionStatus(attemptedAt: now(), ok: ok, message: message, mode: mode.rawValue)
                .record(at: paths.suggestionStatus)
        }
    }

    /// A new folder under `runs/`, named so they sort by time, after removing all but the newest
    /// few. Only called under the lock.
    func makeRunDir() -> URL {
        let runs = workDir.appendingPathComponent("runs", isDirectory: true)
        let fm = FileManager.default
        try? fm.createDirectory(at: runs, withIntermediateDirectories: true)
        let existing = ((try? fm.contentsOfDirectory(atPath: runs.path)) ?? []).sorted()
        for old in existing.dropLast(Self.keptRuns - 1) {
            try? fm.removeItem(at: runs.appendingPathComponent(old))
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss"
        let name = "\(f.string(from: now()))-\(UUID().uuidString.prefix(8))"
        let dir = runs.appendingPathComponent(name, isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
