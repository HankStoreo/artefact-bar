import Foundation

/// What the library looked like the last time the panel opened, so the menu bar mark can show a
/// dot when something is new or updated since. This Mac only, like `OpenHistory`.
public struct Seen: Equatable, Sendable, Codable {
    /// Each artefact's URL and its updated date as text ("" for a shared artefact, which has none).
    public var library: [String: String]

    public init(library: [String: String] = [:]) { self.library = library }

    public init(_ artefacts: [Artefact]) {
        library = Dictionary(
            artefacts.map { ($0.url, $0.updatedOn?.description ?? "") },
            uniquingKeysWith: { first, _ in first })
    }

    /// True when an artefact is missing from what was seen, or its updated date has changed.
    /// Nothing seen yet (a first run) shows nothing: there is nothing to compare against.
    public static func anyNew(in artefacts: [Artefact], since seen: Seen?) -> Bool {
        guard let seen, !seen.library.isEmpty else { return false }
        let now = Seen(artefacts)
        return now.library.contains { seen.library[$0.key] != $0.value }
    }

    public static func read(from url: URL) -> Seen? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Seen.self, from: data)
    }

    public func write(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
