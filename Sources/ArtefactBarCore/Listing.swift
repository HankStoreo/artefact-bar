import Foundation

/// Parses the text that Claude Code's Artifact tool prints for `action: list`, copied verbatim by the
/// sync session. Parsing happens here, in tested code, so the session only has to copy text.
///
/// A page looks like:
///
///     3 published artifacts (most recently opened or updated first):
///     - (mine, web page, not a Doc, pinned) Some title — https://claude.ai/artifact/abc — updated 2026-03-14
///     (More exist: pass `page_token` "…" with the same `scope` to list the next ones.)
///
/// With scope `shared` or `all`, the page opens with a notice about other people's titles, the header
/// reads "N artifacts shared with you" or "N artifacts, published by you or shared with you", and
/// shared rows (`- (shared, …) Title — url`) carry no updated date. A parenthesised note may follow.
public enum Listing {
    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case empty
        case unrecognisedLine(Int, String)
        case countMismatch(expected: Int, found: Int)
        case incomplete

        public var description: String {
            switch self {
            case .empty: "the listing is empty"
            case .unrecognisedLine(let n, let text): "line \(n) not recognised: \(text)"
            case .countMismatch(let expected, let found):
                "page headers promise \(expected) artefacts but \(found) rows were copied"
            case .incomplete: "the last page says more exist; not every page was copied"
            }
        }
    }

    static let row = try? NSRegularExpression(
        pattern: #"^- \((.+?)\) (.+) — (https://\S+)(?: — updated (\d{4}-\d{2}-\d{2}))?\s*$"#)
    static let header = try? NSRegularExpression(pattern: #"^(\d+) (?:published )?artifacts?\b"#)
    /// Notices the tool prints before a page that includes other people's artefacts.
    static let notices = ["<artifact-content-authored-by-others", "This list includes artifacts"]

    /// Every artefact in the listing, de-duplicated by URL (first wins), in listing order.
    public static func parse(_ text: String) -> Result<[Artefact], ParseError> {
        var artefacts: [Artefact] = []
        var seen = Set<String>()
        var promised = 0
        var rows = 0
        var moreExist = false
        var sawHeader = false

        for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
        {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if let n = match(header, line).first.flatMap({ Int($0) }) {
                promised += n
                sawHeader = true
                moreExist = false
                continue
            }
            if notices.contains(where: line.hasPrefix) { continue }
            if line.hasPrefix("(More exist") {
                moreExist = true
                continue
            }
            // Any other parenthesised line is a note from the tool, e.g. about other organisations.
            if line.hasPrefix("(") && line.hasSuffix(")") { continue }
            let groups = match(row, line)
            guard groups.count >= 3 else { return .failure(.unrecognisedLine(index + 1, line)) }
            let day = groups.count > 3 ? Day(groups[3]) : nil
            guard day != nil || groups[0].split(separator: ",").first == "shared" else {
                return .failure(.unrecognisedLine(index + 1, line))
            }
            rows += 1
            let a = artefact(attributes: groups[0], title: groups[1], url: groups[2], day: day)
            if seen.insert(a.url).inserted { artefacts.append(a) }
        }
        guard rows > 0 else { return .failure(.empty) }
        if moreExist { return .failure(.incomplete) }
        if sawHeader && promised != rows {
            return .failure(.countMismatch(expected: promised, found: rows))
        }
        return .success(artefacts)
    }

    /// `mine, web page, not a Doc, pinned` → owner, kind and pinned.
    static func artefact(attributes: String, title: String, url: String, day: Day?) -> Artefact {
        let parts = attributes.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let shared = parts.contains("shared")
        let pinned = parts.contains("pinned")
        let kindParts = parts.filter { !["mine", "shared", "pinned", "not a Doc"].contains($0) }
        var kind = kindParts.first ?? "web page"
        if kind == "Docs" { kind = "Doc" }
        return Artefact(
            url: url, title: title.trimmingCharacters(in: .whitespaces), updatedOn: day,
            pinned: pinned, kind: kind, shared: shared)
    }

    static func match(_ regex: NSRegularExpression?, _ line: String) -> [String] {
        guard let regex,
            let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))
        else { return [] }
        return (1..<m.numberOfRanges).compactMap {
            Range(m.range(at: $0), in: line).map { String(line[$0]) }
        }
    }
}
