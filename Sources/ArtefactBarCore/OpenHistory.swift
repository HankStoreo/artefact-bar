import Foundation

/// What you opened from the panel (`opens.json`), kept on this Mac and nowhere else.
/// The listing gives your own artefacts in opening order but no times, and nothing for shared ones;
/// this fills the gap for Recent, the Older fold and the profile. Losing it costs nothing that matters.
public struct OpenHistory: Equatable, Sendable, Codable {
    public struct Open: Equatable, Sendable, Codable {
        public var url: String
        public var at: Date
        public var shared: Bool

        public init(url: String, at: Date, shared: Bool) {
            self.url = url
            self.at = at
            self.shared = shared
        }
    }

    public static let currentSchema = "artefact-bar.opens.v1"
    /// Opens kept in `recent`, for the profile.
    public static let keepRecent = 100
    /// Last-opened times older than this are dropped.
    public static let keepDays = 90

    public var schema: String
    /// URL → when you last opened it from the panel.
    public var last: [String: Date]
    /// Newest first, at most `keepRecent`.
    public var recent: [Open]

    public init(last: [String: Date] = [:], recent: [Open] = []) {
        schema = Self.currentSchema
        self.last = last
        self.recent = recent
    }

    /// Notes an open at `at`, and drops what is past keeping.
    public mutating func record(_ a: Artefact, at: Date) {
        last[a.url] = at
        recent.insert(Open(url: a.url, at: at, shared: a.shared), at: 0)
        if recent.count > Self.keepRecent { recent.removeLast(recent.count - Self.keepRecent) }
        let horizon = at.addingTimeInterval(-Double(Self.keepDays) * 86_400)
        last = last.filter { $0.value >= horizon }
    }

    /// Reads `url`. A missing or unreadable file is an empty history: it is a convenience, not a record.
    public static func read(from url: URL) -> OpenHistory {
        guard let data = FileManager.default.contents(atPath: url.path),
            let h = try? Manifest.decoder.decode(OpenHistory.self, from: data),
            h.schema == currentSchema
        else { return OpenHistory() }
        return h
    }

    public func write(to url: URL) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(self).write(to: url, options: .atomic)
    }
}

/// Who the panel is laid out for. Readers mostly open other people's artefacts, so
/// *Shared with me* comes straight after Recent; authors get their categories first.
public enum Profile: String, Sendable, CaseIterable {
    case author, reader

    /// Opens needed before the history decides; with fewer, the library's make-up does.
    public static let enoughOpens = 10

    /// `setting` is the config's `profile`: `author`, `reader`, or anything else for automatic.
    /// Automatic: with `enoughOpens` or more recorded, a reader when more than half the recent opens
    /// were of shared artefacts; before that, a reader when more artefacts are shared with you than are yours.
    public static func resolve(
        _ setting: String, history: OpenHistory, artefacts: [Artefact]
    ) -> Profile {
        if let fixed = Profile(rawValue: setting) { return fixed }
        if history.recent.count >= enoughOpens {
            let shared = history.recent.filter(\.shared).count
            return shared * 2 > history.recent.count ? .reader : .author
        }
        let shared = artefacts.filter(\.shared).count
        return shared > artefacts.count - shared ? .reader : .author
    }
}
