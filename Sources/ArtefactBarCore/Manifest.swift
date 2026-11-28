import Foundation

/// One artefact, as a sync adapter reports it. `url` is the key.
public struct Artefact: Hashable, Sendable, Codable {
    public var url: String
    public var title: String
    /// The day it was last updated. The listing gives a date, not a time.
    /// Nil only for a shared artefact: the listing gives no date for those.
    public var updatedOn: Day?
    public var pinned: Bool
    /// Free text from the listing: "web page", "Doc", "Slides", …
    public var kind: String
    /// True when someone else owns it and shared it with you.
    public var shared: Bool
    /// The listing's title when you renamed it in the panel (then `title` is your name for it).
    /// Never written to the manifest: renames live in `categories.json`.
    public var originalTitle: String? = nil

    public init(
        url: String, title: String, updatedOn: Day?, pinned: Bool = false,
        kind: String = "web page",
        shared: Bool = false
    ) {
        self.url = url
        self.title = title
        self.updatedOn = updatedOn
        self.pinned = pinned
        self.kind = kind
        self.shared = shared
    }

    enum CodingKeys: String, CodingKey {
        case url, title, pinned, kind, shared
        case updatedOn = "updated_on"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = try c.decode(String.self, forKey: .url)
        title = try c.decode(String.self, forKey: .title)
        updatedOn = try c.decodeIfPresent(Day.self, forKey: .updatedOn)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "web page"
        shared = try c.decodeIfPresent(Bool.self, forKey: .shared) ?? false
    }
}

/// The local manifest (`artefacts.json`): the public contract.
public struct Manifest: Equatable, Sendable, Codable {
    public var schema: String
    public var syncedAt: Date
    /// Which adapter wrote it, e.g. "claude-code" or "hand".
    public var source: String
    public var artefacts: [Artefact]
    /// `opened`: the array lists your own artefacts most recently opened first, so Recent follows it.
    /// Nil: no meaningful order; Recent goes by `updated_on`.
    public var order: String?

    public static let openedOrder = "opened"

    public init(
        syncedAt: Date, source: String, artefacts: [Artefact], order: String? = nil,
        schema: String = ManifestSchema.current
    ) {
        self.schema = schema
        self.syncedAt = syncedAt
        self.source = source
        self.artefacts = artefacts
        self.order = order
    }

    /// True when Recent can follow the array's order.
    public var orderedByOpening: Bool { order == Self.openedOrder }

    enum CodingKeys: String, CodingKey {
        case schema, source, artefacts, order
        case syncedAt = "synced_at"
    }

    public enum ReadError: Error, Equatable, CustomStringConvertible {
        case missing
        case unreadable(String)
        case wrongSchema(String)
        case invalid(String)

        public var description: String {
            switch self {
            case .missing: "No manifest yet"
            case .unreadable(let why): "Manifest can't be read: \(why)"
            case .wrongSchema(let found):
                "Manifest schema is \(found), expected \(ManifestSchema.current)"
            case .invalid(let why): "Manifest is invalid: \(why)"
            }
        }
    }

    /// Decodes and checks a manifest: the schema is readable, URLs are https and unique, titles are not
    /// empty, and every artefact of your own has `updated_on`.
    public static func decode(_ data: Data) -> Result<Manifest, ReadError> {
        struct Header: Decodable { let schema: String? }
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else {
            return .failure(.unreadable("not JSON"))
        }
        guard let schema = header.schema, ManifestSchema.readable.contains(schema) else {
            return .failure(.wrongSchema(header.schema ?? "missing"))
        }
        let manifest: Manifest
        do {
            manifest = try decoder.decode(Manifest.self, from: data)
        } catch {
            return .failure(.invalid(describe(error)))
        }
        var seen = Set<String>()
        for a in manifest.artefacts {
            guard a.url.hasPrefix("https://") else { return .failure(.invalid("bad url \(a.url)")) }
            guard !a.title.trimmingCharacters(in: .whitespaces).isEmpty else {
                return .failure(.invalid("empty title for \(a.url)"))
            }
            guard a.updatedOn != nil || a.shared else {
                return .failure(.invalid("missing updated_on for \(a.url)"))
            }
            guard seen.insert(a.url).inserted else {
                return .failure(.invalid("duplicate url \(a.url)"))
            }
        }
        return .success(manifest)
    }

    /// Reads the manifest at `url`; a missing file is `.missing`, not an error to shout about.
    public static func read(from url: URL) -> Result<Manifest, ReadError> {
        guard FileManager.default.fileExists(atPath: url.path) else { return .failure(.missing) }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(.unreadable("can't open \(url.lastPathComponent)"))
        }
        return decode(data)
    }

    /// Stable, readable JSON: sorted keys, pretty-printed, ISO 8601 times.
    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(self)
    }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func describe(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return "\(error)" }
        switch e {
        case .keyNotFound(let key, let ctx):
            return "missing \(path(ctx.codingPath + [key]))"
        case .typeMismatch(_, let ctx), .valueNotFound(_, let ctx), .dataCorrupted(let ctx):
            return "\(path(ctx.codingPath)): \(ctx.debugDescription)"
        @unknown default:
            return "\(e)"
        }
    }

    static func path(_ keys: [CodingKey]) -> String {
        keys.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
    }
}
