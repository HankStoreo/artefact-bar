import Foundation

/// The user's settings (one typed config file, defaults in code, no environment variables).
/// Lives at `~/Library/Application Support/artefact-bar/config.json`; every field is optional.
public struct AppConfig: Equatable, Sendable, Codable {
    /// Where the manifest is read from and written to.
    public var manifestPath: String?
    /// Where the category rules are.
    public var categoriesPath: String?
    /// The manifest counts as stale after this many hours. 72 covers a weekend with no syncs.
    public var staleAfterHours: Double
    /// How many rows the Recent section shows. 10 covers nearly every return to recent work.
    public var recentCount: Int
    /// Inside a category, artefacts neither updated nor opened from the panel for this many days
    /// fold into "Older". 0 turns it off.
    public var olderAfterDays: Int
    /// `auto` (default), `author` or `reader`: how the panel orders its sections (see `Profile`).
    public var profile: String
    /// Category rules also place artefacts shared with you. On by default.
    public var rulesIncludeShared: Bool
    /// The cards' colour while the panel is open, as `#RRGGBB`; nil (or unreadable) uses the app's
    /// own orange. See `markRGB`.
    public var markColour: String?
    public var sync: SyncConfig

    public init(
        manifestPath: String? = nil, categoriesPath: String? = nil, staleAfterHours: Double = 72,
        recentCount: Int = 10, olderAfterDays: Int = 14, profile: String = "auto",
        rulesIncludeShared: Bool = true, markColour: String? = nil, sync: SyncConfig = SyncConfig()
    ) {
        self.markColour = markColour
        self.rulesIncludeShared = rulesIncludeShared
        self.olderAfterDays = olderAfterDays
        self.profile = profile
        self.manifestPath = manifestPath
        self.categoriesPath = categoriesPath
        self.staleAfterHours = staleAfterHours
        self.recentCount = recentCount
        self.sync = sync
    }

    enum CodingKeys: String, CodingKey {
        case sync, profile
        case manifestPath = "manifest_path"
        case categoriesPath = "categories_path"
        case staleAfterHours = "stale_after_hours"
        case recentCount = "recent_count"
        case olderAfterDays = "older_after_days"
        case rulesIncludeShared = "rules_include_shared"
        case markColour = "mark_colour"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppConfig()
        manifestPath = try c.decodeIfPresent(String.self, forKey: .manifestPath)
        categoriesPath = try c.decodeIfPresent(String.self, forKey: .categoriesPath)
        staleAfterHours =
            try c.decodeIfPresent(Double.self, forKey: .staleAfterHours) ?? d.staleAfterHours
        recentCount = try c.decodeIfPresent(Int.self, forKey: .recentCount) ?? d.recentCount
        olderAfterDays =
            try c.decodeIfPresent(Int.self, forKey: .olderAfterDays) ?? d.olderAfterDays
        profile = try c.decodeIfPresent(String.self, forKey: .profile) ?? d.profile
        rulesIncludeShared =
            try c.decodeIfPresent(Bool.self, forKey: .rulesIncludeShared) ?? d.rulesIncludeShared
        markColour = try c.decodeIfPresent(String.self, forKey: .markColour)
        sync = try c.decodeIfPresent(SyncConfig.self, forKey: .sync) ?? d.sync
    }

    /// `mark_colour` as red, green and blue from 0 to 1, or nil when unset or not `#RRGGBB`.
    public var markRGB: (red: Double, green: Double, blue: Double)? {
        guard var hex = markColour?.trimmingCharacters(in: .whitespaces) else { return nil }
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let v = UInt32(hex, radix: 16) else {
            return nil
        }
        return (Double(v >> 16 & 0xFF) / 255, Double(v >> 8 & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    /// Reads the config; a missing file gives the defaults.
    public static func read(from url: URL) -> Result<AppConfig, Manifest.ReadError> {
        guard let data = FileManager.default.contents(atPath: url.path) else {
            return .success(AppConfig())
        }
        do {
            return .success(try JSONDecoder().decode(AppConfig.self, from: data))
        } catch {
            return .failure(.invalid("config.json: \(Manifest.describe(error))"))
        }
    }
}

public struct SyncConfig: Equatable, Sendable, Codable {
    /// Path to the `claude` executable; nil looks in the usual install locations.
    public var claudePath: String?
    /// Folder the sync session runs in. Claude Code must trust it once (see the README).
    public var workDir: String?
    /// Give up after this many seconds.
    public var timeoutSeconds: Double
    /// `all` (default: yours and those shared with you), `mine` or `shared`.
    public var scope: String
    /// Model for the sync session; nil uses Claude Code's default.
    public var model: String?

    public init(
        claudePath: String? = nil, workDir: String? = nil, timeoutSeconds: Double = 420,
        scope: String = "all", model: String? = nil
    ) {
        self.claudePath = claudePath
        self.workDir = workDir
        self.timeoutSeconds = timeoutSeconds
        self.scope = scope
        self.model = model
    }

    enum CodingKeys: String, CodingKey {
        case scope, model
        case claudePath = "claude_path"
        case workDir = "work_dir"
        case timeoutSeconds = "timeout_seconds"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SyncConfig()
        claudePath = try c.decodeIfPresent(String.self, forKey: .claudePath)
        workDir = try c.decodeIfPresent(String.self, forKey: .workDir)
        timeoutSeconds =
            try c.decodeIfPresent(Double.self, forKey: .timeoutSeconds) ?? d.timeoutSeconds
        scope = try c.decodeIfPresent(String.self, forKey: .scope) ?? d.scope
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? d.model
    }
}

/// Resolved file locations. `home` is injected so tests never touch the real home folder.
public struct Paths: Equatable, Sendable {
    public let support: URL

    public init(home: URL) {
        support = home.appendingPathComponent(
            "Library/Application Support/artefact-bar", isDirectory: true)
    }

    public static var user: Paths { Paths(home: FileManager.default.homeDirectoryForCurrentUser) }

    public var config: URL { support.appendingPathComponent("config.json") }
    public var syncStatus: URL { support.appendingPathComponent("sync-status.json") }
    /// What you opened from the panel; see `OpenHistory`.
    public var opens: URL { support.appendingPathComponent("opens.json") }
    /// Pins and unpins waiting for the sync; see `PinQueue`.
    public var pins: URL { support.appendingPathComponent("pins.json") }
    /// The library as it was when the panel last opened; see `Seen`.
    public var seen: URL { support.appendingPathComponent("seen.json") }
    /// Categories Claude suggested, waiting for Keep or Not now; see `Suggestions`.
    public var suggestions: URL { support.appendingPathComponent("suggestions.json") }
    /// The last suggestion job's result, apart from the catalogue sync's.
    public var suggestionStatus: URL { support.appendingPathComponent("suggestion-status.json") }

    public func manifest(_ c: AppConfig) -> URL {
        c.manifestPath.map { expand($0) } ?? support.appendingPathComponent("artefacts.json")
    }

    public func categories(_ c: AppConfig) -> URL {
        c.categoriesPath.map { expand($0) } ?? support.appendingPathComponent("categories.json")
    }

    public func workDir(_ c: AppConfig) -> URL {
        c.sync.workDir.map { expand($0) }
            ?? support.appendingPathComponent("sync", isDirectory: true)
    }

    func expand(_ path: String) -> URL {
        let home = support.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home.appendingPathComponent(String(path.dropFirst(2))) }
        return URL(fileURLWithPath: path)
    }
}

/// The last sync attempt, written by the sync adapter and shown by the app.
public struct SyncStatus: Equatable, Sendable, Codable {
    public var attemptedAt: Date
    public var ok: Bool
    public var message: String
    /// The `claude` CLI version this attempt ran with, when it could be read.
    public var claudeVersion: String?
    /// The version the most recent good sync ran with, carried forward across failures.
    public var lastGoodClaudeVersion: String?
    /// The listing scope of a good sync (`all`, `mine` or `shared`), so a scope change isn't
    /// mistaken for a listing that lost artefacts. Carried forward across failures.
    public var scope: String?

    public init(
        attemptedAt: Date, ok: Bool, message: String, claudeVersion: String? = nil,
        lastGoodClaudeVersion: String? = nil
    ) {
        self.attemptedAt = attemptedAt
        self.ok = ok
        self.message = message
        self.claudeVersion = claudeVersion
        self.lastGoodClaudeVersion = lastGoodClaudeVersion
    }

    enum CodingKeys: String, CodingKey {
        case ok, message
        case attemptedAt = "attempted_at"
        case claudeVersion = "claude_version"
        case lastGoodClaudeVersion = "last_good_claude_version"
        case scope
    }

    /// When the CLI differs from the one the last good sync used: "from 2.0.1 to 2.1.0".
    public var claudeChange: String? {
        guard let now = claudeVersion, let good = lastGoodClaudeVersion, now != good else {
            return nil
        }
        return "from \(good) to \(now)"
    }

    /// This status with the CLI version recorded and the last good one carried from `previous`.
    /// A failure after the CLI changed says so, since a new CLI has broken the sync before.
    public func stamped(claude version: String?, previous: SyncStatus?) -> SyncStatus {
        var s = self
        s.claudeVersion = version
        s.lastGoodClaudeVersion =
            ok && version != nil
            ? version
            : previous?.lastGoodClaudeVersion
                ?? (previous?.ok == true ? previous?.claudeVersion : nil)
        if !ok { s.scope = s.scope ?? previous?.scope }
        if !ok, let change = s.claudeChange {
            s.message += " (Claude Code changed \(change) since the last good sync.)"
        }
        return s
    }

    /// Writes the status atomically, in the same format `read` expects.
    public func write(to url: URL) {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        guard let data = try? e.encode(self) else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    public static func read(from url: URL) -> SyncStatus? {
        guard let data = FileManager.default.contents(atPath: url.path) else { return nil }
        return try? Manifest.decoder.decode(SyncStatus.self, from: data)
    }

    /// Records a catalogue sync's result at `url`: stamps the CLI version against the status
    /// already there and writes it, unless the file already holds a newer attempt, which an older
    /// job must never replace. Returns what the file holds afterwards. Call it under the job lock.
    @discardableResult
    public static func record(_ status: SyncStatus, claude: String?, at url: URL) -> SyncStatus {
        let previous = read(from: url)
        if let previous, previous.attemptedAt > status.attemptedAt { return previous }
        let stamped = status.stamped(claude: claude, previous: previous)
        stamped.write(to: url)
        return stamped
    }
}

/// The last category suggestion job (`suggestion-status.json`), kept apart from the catalogue
/// sync's status so a suggestion can neither hide a failed sync nor count as a good one.
public struct SuggestionStatus: Equatable, Sendable, Codable {
    public var attemptedAt: Date
    public var ok: Bool
    public var message: String
    /// `new` or `sort`.
    public var mode: String

    public init(attemptedAt: Date, ok: Bool, message: String, mode: String) {
        self.attemptedAt = attemptedAt
        self.ok = ok
        self.message = message
        self.mode = mode
    }

    enum CodingKeys: String, CodingKey {
        case ok, message, mode
        case attemptedAt = "attempted_at"
    }

    /// Writes atomically, unless the file already holds a newer attempt. Returns what it holds.
    @discardableResult
    public func record(at url: URL) -> SuggestionStatus {
        if let previous = Self.read(from: url), previous.attemptedAt > attemptedAt {
            return previous
        }
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        if let data = try? e.encode(self) {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
        return self
    }

    public static func read(from url: URL) -> SuggestionStatus? {
        guard let data = FileManager.default.contents(atPath: url.path) else { return nil }
        return try? Manifest.decoder.decode(SuggestionStatus.self, from: data)
    }
}
