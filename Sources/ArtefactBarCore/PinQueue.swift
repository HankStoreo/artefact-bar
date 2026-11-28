import Foundation

/// Pins and unpins asked for from the panel, waiting for the sync (`pins.json`).
/// The app never calls claude.ai: the sync session pins with Claude Code's Artifact tool, and the
/// listing it copies afterwards says whether that worked. claude.ai's pins stay the one list.
///
/// Each request carries the desired state for one artefact and a revision number from a counter
/// the file keeps, so a newer choice can always be told from an older one, even within the same
/// second. A sync claims the requests it is about to try and, afterwards, settles exactly those
/// revisions: a request made while it ran has a newer revision and is left for the next pass.
public struct PinQueue: Equatable, Sendable, Codable {
    public static let schemaV2 = "artefact-bar.pins.v2"

    public struct Request: Equatable, Sendable, Codable {
        public var url: String
        /// True to pin, false to unpin.
        public var pin: Bool
        public var requestedAt: Date
        /// Syncs that tried it and found it not done.
        public var attempts: Int
        /// Increases with every request made; the newest choice for a URL has the highest.
        public var revision: Int
        /// True while a sync job may be carrying it out. The job lock means only one job runs, so
        /// a job that starts treats any earlier claim as stale and claims again.
        public var claimed: Bool

        public init(
            url: String, pin: Bool, requestedAt: Date, attempts: Int = 0, revision: Int = 0,
            claimed: Bool = false
        ) {
            self.url = url
            self.pin = pin
            self.requestedAt = requestedAt
            self.attempts = attempts
            self.revision = revision
            self.claimed = claimed
        }

        enum CodingKeys: String, CodingKey {
            case url, pin, attempts, revision, claimed
            case requestedAt = "requested_at"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            url = try c.decode(String.self, forKey: .url)
            pin = try c.decode(Bool.self, forKey: .pin)
            requestedAt = try c.decode(Date.self, forKey: .requestedAt)
            attempts = try c.decodeIfPresent(Int.self, forKey: .attempts) ?? 0
            revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
            // A v1 request that was tried may still be in a running older sync: keep it claimed.
            claimed = try c.decodeIfPresent(Bool.self, forKey: .claimed) ?? (attempts > 0)
        }

        /// True for a URL safe to put in the sync prompt: https, no spaces or quotes.
        public var isSafe: Bool {
            url.hasPrefix("https://")
                && !url.contains { $0.isWhitespace || $0 == "\"" || $0 == "\\" || $0 == "`" }
        }

        /// The same request: one URL at one revision.
        public func matches(_ other: Request) -> Bool {
            url == other.url && revision == other.revision
        }
    }

    /// What `settle` found.
    public struct Outcome: Equatable, Sendable {
        public var done = 0
        /// Given up on: tried `maxAttempts` times, the artefact is no longer listed, or its URL
        /// is not safe to send.
        public var failed = 0

        public init(done: Int = 0, failed: Int = 0) {
            self.done = done
            self.failed = failed
        }
    }

    /// Why the queue couldn't be changed.
    public enum UpdateError: Error, Equatable, CustomStringConvertible {
        case lock(FileLock.Failure)

        public var description: String {
            switch self {
            case .lock(let f): "the pin queue is locked: \(f)"
            }
        }
    }

    public static let maxAttempts = 3

    public var schema: String?
    /// The last revision handed out.
    public var revision: Int
    public var requests: [Request]

    public init(requests: [Request] = [], revision: Int? = nil) {
        self.requests = requests
        self.revision = revision ?? (requests.map(\.revision).max() ?? 0)
        self.schema = Self.schemaV2
    }

    enum CodingKeys: String, CodingKey { case schema, revision, requests }

    /// Reads v2, and v1 (no `schema`, no revisions): v1 requests are numbered in file order.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(String.self, forKey: .schema)
        var requests = try c.decodeIfPresent([Request].self, forKey: .requests) ?? []
        var top = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        for i in requests.indices where requests[i].revision == 0 {
            top += 1
            requests[i].revision = top
        }
        self.requests = requests
        revision = max(top, requests.map(\.revision).max() ?? 0)
    }

    public func waiting(_ url: String) -> Request? { requests.first { $0.url == url } }

    /// The artefacts as the panel should show them: a waiting request decides `pinned`.
    public func applied(to artefacts: [Artefact]) -> [Artefact] {
        guard !requests.isEmpty else { return artefacts }
        return artefacts.map { a in
            var a = a
            if let r = waiting(a.url) { a.pinned = r.pin }
            return a
        }
    }

    /// Asks for `a` (as the manifest lists it) to be pinned or unpinned. The newest choice
    /// replaces any waiting one. Asking for what the manifest already shows withdraws a waiting
    /// request only if no sync has claimed it; a claimed one may already have been carried out,
    /// so the new choice is kept as a request of its own and the sync makes sure of it.
    public mutating func request(_ a: Artefact, pin: Bool, at: Date) {
        revision += 1
        let existing = requests.firstIndex { $0.url == a.url }
        if let i = existing, !requests[i].claimed, a.pinned == pin {
            requests.remove(at: i)
            return
        }
        guard existing != nil || a.pinned != pin else { return }
        let new = Request(url: a.url, pin: pin, requestedAt: at, revision: revision)
        if let i = existing { requests[i] = new } else { requests.append(new) }
    }

    /// Claims every waiting request for the job about to run and returns them, exactly as
    /// claimed. Requests whose URL isn't safe for the prompt are dropped and counted.
    public mutating func claim() -> (claimed: [Request], dropped: Int) {
        let unsafe = requests.filter { !$0.isSafe }.count
        requests.removeAll { !$0.isSafe }
        for i in requests.indices { requests[i].claimed = true }
        return (requests, unsafe)
    }

    /// Requests made since the last claim that haven't been tried: they deserve a pass now,
    /// unlike ones that were tried and are waiting for a retry on a later sync.
    public var fresh: [Request] { requests.filter { !$0.claimed && $0.attempts == 0 } }

    /// After a sync that tried `tried`, against the listing it then copied: requests the listing
    /// confirms are done; those it doesn't count an attempt, and are given up after `maxAttempts` or
    /// when the artefact is gone. Only the exact revisions tried are settled: a newer request for
    /// the same artefact, made while the sync ran, is left alone.
    public mutating func settle(tried: [Request], listing: [Artefact]) -> Outcome {
        var outcome = Outcome()
        let listed = Dictionary(listing.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        requests = requests.compactMap { r in
            guard tried.contains(where: { $0.matches(r) }) else { return r }
            guard let a = listed[r.url] else {
                outcome.failed += 1
                return nil
            }
            if a.pinned == r.pin {
                outcome.done += 1
                return nil
            }
            var r = r
            r.attempts += 1
            r.claimed = false
            if r.attempts >= Self.maxAttempts {
                outcome.failed += 1
                return nil
            }
            return r
        }
        return outcome
    }

    /// After a sync that tried `tried` but produced no usable listing: nothing is known, so the
    /// claims are released and the requests wait for the next sync, counting an attempt.
    public mutating func release(tried: [Request]) -> Outcome {
        var outcome = Outcome()
        requests = requests.compactMap { r in
            guard tried.contains(where: { $0.matches(r) }) else { return r }
            var r = r
            r.claimed = false
            r.attempts += 1
            if r.attempts >= Self.maxAttempts {
                outcome.failed += 1
                return nil
            }
            return r
        }
        return outcome
    }

    /// Reads `url`; a missing or unreadable file is an empty queue.
    public static func read(from url: URL) -> PinQueue {
        guard let data = FileManager.default.contents(atPath: url.path),
            let q = try? Manifest.decoder.decode(PinQueue.self, from: data)
        else { return PinQueue() }
        return q
    }

    public func write(to url: URL) throws {
        var copy = self
        copy.schema = Self.schemaV2
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(copy).write(to: url, options: .atomic)
    }

    /// The lock file guarding `url`.
    public static func lockURL(for url: URL) -> URL { url.appendingPathExtension("lock") }

    /// Reads, changes and writes the queue at `url` under a lock, so the app and the sync can't
    /// overwrite each other's edits. Returns what `change` returned. If the lock can't be taken
    /// nothing is read or written, and the error says why.
    @discardableResult
    public static func update<T>(at url: URL, _ change: (inout PinQueue) -> T) throws -> T {
        let lock: FileLock
        switch FileLock.acquire(lockURL(for: url), wait: true) {
        case .success(let l): lock = l
        case .failure(let f): throw UpdateError.lock(f)
        }
        defer { lock.release() }
        var q = read(from: url)
        let result = change(&q)
        try q.write(to: url)
        return result
    }
}
