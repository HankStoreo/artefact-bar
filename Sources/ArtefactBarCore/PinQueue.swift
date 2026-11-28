import Foundation

/// Pins and unpins asked for from the panel, waiting for the next sync (`pins.json`).
/// The app never calls claude.ai: the sync session pins with Claude Code's Artifact tool, and the
/// listing it copies afterwards says whether that worked. claude.ai's pins stay the one list.
public struct PinQueue: Equatable, Sendable, Codable {
    public struct Request: Equatable, Sendable, Codable {
        public var url: String
        /// True to pin, false to unpin.
        public var pin: Bool
        public var requestedAt: Date
        /// Syncs that tried it and found it not done.
        public var attempts: Int

        public init(url: String, pin: Bool, requestedAt: Date, attempts: Int = 0) {
            self.url = url
            self.pin = pin
            self.requestedAt = requestedAt
            self.attempts = attempts
        }

        enum CodingKeys: String, CodingKey {
            case url, pin, attempts
            case requestedAt = "requested_at"
        }

        /// True for a URL safe to put in the sync prompt: https, no spaces or quotes.
        public var isSafe: Bool {
            url.hasPrefix("https://")
                && !url.contains { $0.isWhitespace || $0 == "\"" || $0 == "\\" || $0 == "`" }
        }
    }

    /// What `settle` found.
    public struct Outcome: Equatable, Sendable {
        public var done = 0
        /// Given up on: tried `maxAttempts` times, or the artefact is no longer listed.
        public var failed = 0

        public init(done: Int = 0, failed: Int = 0) {
            self.done = done
            self.failed = failed
        }
    }

    public static let maxAttempts = 3

    public var requests: [Request]

    public init(requests: [Request] = []) {
        self.requests = requests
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

    /// Asks for `a` (as the manifest lists it) to be pinned or unpinned. Asking for what the manifest
    /// already shows just withdraws a waiting request.
    public mutating func request(_ a: Artefact, pin: Bool, at: Date) {
        requests.removeAll { $0.url == a.url }
        if a.pinned != pin { requests.append(Request(url: a.url, pin: pin, requestedAt: at)) }
    }

    /// After a sync that tried `tried`, against the listing it then copied: requests the listing
    /// confirms are done; those it doesn't count an attempt, and are given up after `maxAttempts` or
    /// when the artefact is gone. Requests made while the sync ran are left alone.
    public mutating func settle(tried: [Request], listing: [Artefact]) -> Outcome {
        var outcome = Outcome()
        let listed = Dictionary(listing.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        requests = requests.compactMap { r in
            guard tried.contains(where: { $0.url == r.url && $0.requestedAt == r.requestedAt })
            else { return r }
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
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(self).write(to: url, options: .atomic)
    }

    /// Reads, changes and writes the queue at `url` under a lock, so the app and the sync can't
    /// overwrite each other's edits. Returns what `change` returned.
    @discardableResult
    public static func update<T>(at url: URL, _ change: (inout PinQueue) -> T) throws -> T {
        let lock = FileLock(url.appendingPathExtension("lock"), wait: true)
        defer { lock?.release() }
        var q = read(from: url)
        let result = change(&q)
        try q.write(to: url)
        return result
    }
}
