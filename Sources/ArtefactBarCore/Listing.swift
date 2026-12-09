import Foundation

/// Parses the text that Claude Code's Artifact tool prints for `action: list`, copied verbatim by the
/// sync session. Parsing happens here, in tested code, so the session only has to copy text. This
/// is the Claude Code adapter's parser: the manifest, which other adapters write, never sees it.
///
/// A page looks like:
///
///     3 published artifacts (most recently opened or updated first):
///     - (mine, web page, not a Doc, pinned) Some title — https://claude.ai/artifact/abc — updated 2026-03-14
///     (More exist: pass `page_token` "…" with the same `scope` to list the next ones.)
///
/// With scope `shared` or `all`, the page opens with a notice about other people's titles, the header
/// reads "N artifacts shared with you" or "N artifacts, published by you or shared with you", and
/// shared rows (`- (shared, …) Title — url`) carry no updated date. Since Claude Code 2.1.336 a
/// row may end "— you opened <ISO time>"; it is accepted and not kept. A parenthesised note may follow
/// the rows. Each header counts the rows on its own page.
///
/// The parse is strict about structure, because the session's copy is the only evidence of what
/// the tool returned: every page starts with a header, its rows match the header's count, every
/// page but the last ends with a "(More exist …)" line and the last does not, no page token or
/// artefact appears twice (except one listed once as yours and once as shared, which the tool
/// does for your own artefacts that are also shared with you; the first row wins), and with a scope given every header and row fits it. What it cannot
/// prove is that a copy which leaves out whole pages *and* their continuation lines is short:
/// such a copy is self-consistent. The sync's reduction check (`Syncer`) narrows that case.
public enum Listing {
    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case empty
        case unrecognisedLine(Int, String)
        case rowBeforeHeader(Int)
        case countMismatch(expected: Int, found: Int)
        case incomplete
        case unexpectedPage(Int)
        case repeatedPage(Int)
        case duplicateArtefact(String)
        case wrongScope(Int, String)

        public var description: String {
            switch self {
            case .empty: "the listing is empty"
            case .unrecognisedLine(let n, let text): "line \(n) not recognised: \(text)"
            case .rowBeforeHeader(let n): "line \(n) is a row outside any page"
            case .countMismatch(let expected, let found):
                "a page header promises \(expected) artefacts but \(found) rows were copied"
            case .incomplete: "the last page says more exist; not every page was copied"
            case .unexpectedPage(let n): "line \(n) starts a page after the last page"
            case .repeatedPage(let n): "line \(n) repeats a page already copied"
            case .duplicateArtefact(let url): "\(url) is listed twice"
            case .wrongScope(let n, let scope): "line \(n) doesn't belong to scope \(scope)"
            }
        }
    }

    static let row = try? NSRegularExpression(
        pattern:
            #"^- \((.+?)\) (.+) — (https://\S+)(?: — updated (\d{4}-\d{2}-\d{2}))?(?: — you opened \S+)?\s*$"#
    )
    /// "N published artifacts", "N artifacts shared with you", "N artifacts, published by you or
    /// shared with you"; the second group tells the scope apart.
    static let header = try? NSRegularExpression(
        pattern:
            #"^(\d+) (published artifacts?|artifacts? shared with you|artifacts?, published by you or shared with you)\b"#
    )
    static let token = try? NSRegularExpression(pattern: #"page_token` "([^"]+)""#)
    /// An artefact link as the tool prints it.
    static let artefactURL = try? NSRegularExpression(
        pattern: #"^https://claude\.ai/(?:code/)?artifact/[A-Za-z0-9_-]+$"#)
    /// Notices the tool prints before a page that includes other people's artefacts.
    static let notices = ["<artifact-content-authored-by-others", "This list includes artifacts"]

    /// The scope a header belongs to.
    static func scope(ofHeader kind: String) -> String {
        if kind.hasPrefix("published") { return "mine" }
        if kind.hasSuffix("shared with you") && !kind.contains("published") { return "shared" }
        return "all"
    }

    struct Page {
        let line: Int
        let promised: Int
        var rows = 0
        var continued = false
    }

    /// Every artefact in the listing, in listing order. With `scope` (`all`, `mine` or `shared`)
    /// every page must be a listing of that scope. A listing with one page whose header counts
    /// zero is a recognised empty result; blank text is not.
    public static func parse(_ text: String, scope expected: String? = nil)
        -> Result<[Artefact], ParseError>
    {
        var artefacts: [Artefact] = []
        /// URL → whether its row was a shared one.
        var seen: [String: Bool] = [:]
        var tokens = Set<String>()
        var pages: [Page] = []

        func close(_ page: Page?) -> ParseError? {
            guard let page, page.rows != page.promised else { return nil }
            return .countMismatch(expected: page.promised, found: page.rows)
        }

        for (index, raw) in text.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
        {
            let n = index + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let head = match(header, line)
            if head.count == 2, let count = Int(head[0]) {
                if let last = pages.last {
                    if let e = close(last) { return .failure(e) }
                    guard last.continued else { return .failure(.unexpectedPage(n)) }
                }
                if let expected, scope(ofHeader: head[1]) != expected {
                    return .failure(.wrongScope(n, expected))
                }
                pages.append(Page(line: n, promised: count))
                continue
            }
            if notices.contains(where: line.hasPrefix) {
                // Only before a page's rows: the notice introduces a page.
                guard pages.last.map({ $0.continued }) ?? true else {
                    return .failure(.unrecognisedLine(n, line))
                }
                continue
            }
            if line.hasPrefix("(More exist") {
                guard var page = pages.popLast(), !page.continued else {
                    return .failure(.unrecognisedLine(n, line))
                }
                if let t = match(token, line).first, !tokens.insert(t).inserted {
                    return .failure(.repeatedPage(n))
                }
                page.continued = true
                pages.append(page)
                continue
            }
            // Any other parenthesised line is a note from the tool, e.g. about other organisations.
            if line.hasPrefix("(") && line.hasSuffix(")") {
                guard !pages.isEmpty else { return .failure(.unrecognisedLine(n, line)) }
                continue
            }
            let groups = match(row, line)
            guard groups.count >= 3 else { return .failure(.unrecognisedLine(n, line)) }
            guard var page = pages.popLast() else { return .failure(.rowBeforeHeader(n)) }
            guard !page.continued else { return .failure(.unrecognisedLine(n, line)) }
            guard matches(artefactURL, groups[2]) else {
                return .failure(.unrecognisedLine(n, line))
            }
            let day = groups.count > 3 ? Day(groups[3]) : nil
            let owner = groups[0].split(separator: ",").first.map(String.init) ?? ""
            guard day != nil || owner == "shared" else {
                return .failure(.unrecognisedLine(n, line))
            }
            if let expected, expected != "all", owner != (expected == "mine" ? "mine" : "shared") {
                return .failure(.wrongScope(n, expected))
            }
            page.rows += 1
            pages.append(page)
            let a = artefact(attributes: groups[0], title: groups[1], url: groups[2], day: day)
            // The tool lists an artefact of yours that is also shared with you twice, once as
            // yours and once as shared: keep the first. The same row twice is a repeat.
            if let earlier = seen[a.url] {
                guard earlier != a.shared else { return .failure(.duplicateArtefact(a.url)) }
                continue
            }
            seen[a.url] = a.shared
            artefacts.append(a)
        }
        // Blank text, or only notices: no page at all, which is never a usable result.
        guard let last = pages.last else { return .failure(.empty) }
        if last.continued { return .failure(.incomplete) }
        if let e = close(last) { return .failure(e) }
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

    static func matches(_ regex: NSRegularExpression?, _ text: String) -> Bool {
        guard let regex else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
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
