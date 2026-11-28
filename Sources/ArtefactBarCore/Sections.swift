import Foundation

/// One section of the panel: Pinned, Recent, a category, Shared with me, or Hidden.
public struct Section: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        case pinned, recent, shared, hidden
        case category(String)

        /// Categories, Shared with me and Hidden fold; Pinned and Recent are always open.
        public var folds: Bool { self != .pinned && self != .recent }
    }

    public let kind: Kind
    public let title: String
    public let symbol: String?
    public let artefacts: [Artefact]
    /// A category's artefacts not updated within `olderAfterDays`, folded under "Older".
    public var older: [Artefact] = []

    /// Stable and namespaced, so a category called "Recent" can't be confused with Recent:
    /// fold state, selection and row identities all key on this, never on the title.
    public var id: String {
        switch kind {
        case .pinned: "section:pinned"
        case .recent: "section:recent"
        case .shared: Sections.sharedID
        case .hidden: "section:hidden"
        case .category(let name): Sections.categoryID(name)
        }
    }
    public var total: Int { artefacts.count + older.count }
}

/// Builds the panel's sections from a manifest. Pure: the same inputs give the same output.
public enum Sections {
    public static let sharedTitle = "Shared with me"
    /// Section identities (`Section.id`) for the sections that aren't categories.
    public static let sharedID = "section:shared"
    /// The identity of the section for category `name`.
    public static func categoryID(_ name: String) -> String { "category:" + name }
    public static let hiddenTitle = "Hidden"
    /// Your own artefacts when there are no categories.
    public static let allYoursTitle = "All yours"

    /// Titles show as `categoriser.displayed` gives them (your renames).
    /// - Pinned: every pinned artefact, yours or shared, hidden or not, alphabetical.
    /// - Recent: the first `recentCount` of `recentOrder`: yours, plus shared ones you opened from
    ///   the panel.
    /// - One section per category, A to Z by name, titles A to Z within; Uncategorised last. Shared
    ///   artefacts join a category when you moved them there, or when a rule matches and
    ///   `includeShared` is on. With no categories at all, Uncategorised is called
    ///   *All yours* and is left out when Recent already shows every one of them.
    ///   With `today` and
    ///   `olderAfterDays` > 0, and no query, artefacts neither updated nor opened from the panel
    ///   within that many days go in `older`.
    /// - Shared with me: everything shared with you that no category holds, alphabetical. After the categories for an
    ///   author, straight after Recent for a reader.
    /// - Hidden: everything you hid, alphabetical. Hidden artefacts appear nowhere else but Pinned.
    /// - A non-empty `query` filters every section; empty sections are left out.
    public static func build(
        _ artefacts: [Artefact], categoriser: Categoriser, query: String = "",
        recentCount: Int = 10,
        orderedByOpening: Bool = false, today: Day? = nil, olderAfterDays: Int = 0,
        opened: [String: Date] = [:], syncedAt: Date = .distantPast, calendar: Calendar = .current,
        profile: Profile = .author, includeShared: Bool = true
    ) -> [Section] {
        let shown = artefacts.map(categoriser.displayed).filter { matches($0, query) }
        let alphabetical = shown.sorted(by: titleOrder)
        let visible = alphabetical.filter { !categoriser.isHidden($0) }
        let own = shown.filter { !$0.shared && !categoriser.isHidden($0) }
        let byUpdate =
            orderedByOpening
            ? own
            : own.sorted { a, b in
                a.updatedOn != b.updatedOn
                    ? (a.updatedOn ?? .distantPast) > (b.updatedOn ?? .distantPast)
                    : titleOrder(a, b)
            }
        let recent = recentOrder(
            own: byUpdate, shared: visible.filter { $0.shared && opened[$0.url] != nil },
            opened: opened, syncedAt: syncedAt, calendar: calendar)

        var sections: [Section] = []
        func section(_ kind: Section.Kind, _ title: String, _ symbol: String?, _ items: [Artefact])
            -> [Section]
        {
            items.isEmpty
                ? [] : [Section(kind: kind, title: title, symbol: symbol, artefacts: items)]
        }
        sections += section(.pinned, "Pinned", "pin", alphabetical.filter(\.pinned))
        sections += section(.recent, "Recent", "clock", Array(recent.prefix(max(0, recentCount))))

        var byCategory: [String: [Artefact]] = [:]
        var placedShared: Set<String> = []
        for a in visible {
            guard let name = categoriser.placement(for: a, includeShared: includeShared) else {
                continue
            }
            byCategory[name, default: []].append(a)
            if a.shared { placedShared.insert(a.url) }
        }
        let noCategories = categoriser.names.isEmpty
        if noCategories, let mine = byCategory[Categoriser.uncategorised] {
            let inRecent = Set(recent.prefix(max(0, recentCount)).map(\.url))
            if mine.allSatisfy({ inRecent.contains($0.url) }) {
                byCategory[Categoriser.uncategorised] = nil
            }
        }
        let folding = query.isEmpty && olderAfterDays > 0 ? today : nil
        let isOlder: (Artefact) -> Bool = { a in
            guard let folding else { return false }
            let openedOn = opened[a.url].map { Day($0, calendar: calendar) }
            guard let last = [a.updatedOn, openedOn].compactMap({ $0 }).max() else { return false }
            return last.days(to: folding) > olderAfterDays
        }
        var categories: [Section] = []
        for name in categoriser.names + [Categoriser.uncategorised] {
            guard let items = byCategory.removeValue(forKey: name), !items.isEmpty else { continue }
            categories.append(
                Section(
                    kind: .category(name),
                    title: noCategories && name == Categoriser.uncategorised ? allYoursTitle : name,
                    symbol: categoriser.symbol(for: name) ?? "folder",
                    artefacts: items.filter { !isOlder($0) }, older: items.filter(isOlder)))
        }
        let shared = section(
            .shared, sharedTitle, "person.2",
            visible.filter { $0.shared && !placedShared.contains($0.url) })
        sections += profile == .reader ? shared + categories : categories + shared
        sections += section(
            .hidden, hiddenTitle, "eye.slash", alphabetical.filter(categoriser.isHidden))
        return sections
    }

    /// Recent's order, merging two timelines: the manifest's (your own artefacts, most recently
    /// opened first as of the sync, or by update) and the panel's own record of what you opened.
    /// - Anything opened from the panel since the sync comes first, newest first: the listing can't
    ///   know about it yet.
    /// - Then your own artefacts in the manifest's order. A shared artefact you opened from the panel
    ///   goes in before the first of yours that was surely last active earlier: by the time you
    ///   last opened it from the panel or the day it was updated, or that of anything below it.
    /// - Shared artefacts never opened from the panel are left out; the listing gives them no order.
    public static func recentOrder(
        own: [Artefact], shared: [Artefact], opened: [String: Date], syncedAt: Date,
        calendar: Calendar
    ) -> [Artefact] {
        func time(_ a: Artefact) -> Date { opened[a.url] ?? .distantPast }
        let fresh = (own + shared).filter { time($0) > syncedAt }.sorted { time($0) > time($1) }
        let freshURLs = Set(fresh.map(\.url))
        let rest = own.filter { !freshURLs.contains($0.url) }
        var bounds = Array(repeating: Date.distantPast, count: rest.count)
        var floor = Date.distantPast
        for i in rest.indices.reversed() {
            let updated =
                rest[i].updatedOn.flatMap {
                    calendar.date(from: DateComponents(year: $0.year, month: $0.month, day: $0.day))
                } ?? .distantPast
            floor = max(floor, time(rest[i]), updated)
            bounds[i] = floor
        }
        var waiting = shared.filter { !freshURLs.contains($0.url) }.sorted { time($0) > time($1) }
        var out = fresh
        for (i, a) in rest.enumerated() {
            while let s = waiting.first, time(s) > bounds[i] {
                out.append(s)
                waiting.removeFirst()
            }
            out.append(a)
        }
        return out + waiting
    }

    /// Titles, as shown and ignoring case, that more than one artefact has. Those rows show the
    /// date the artefact was updated rather than "3d ago", to tell them apart.
    public static func repeatedTitles(_ artefacts: [Artefact]) -> Set<String> {
        var seen: [String: Int] = [:]
        for a in artefacts { seen[a.title.lowercased(), default: 0] += 1 }
        return Set(seen.filter { $0.value > 1 }.keys)
    }

    /// Every word of the query appears in the title, ignoring case and accents. A renamed artefact
    /// matches on either name.
    public static func matches(_ a: Artefact, _ query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        let text = [a.title, a.originalTitle].compactMap { $0 }.joined(separator: " ")
        return words.allSatisfy {
            text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    static func titleOrder(_ a: Artefact, _ b: Artefact) -> Bool {
        let c = a.title.localizedStandardCompare(b.title)
        return c == .orderedSame ? a.url < b.url : c == .orderedAscending
    }
}

/// Human labels, computed against an injected `now`.
public enum Labels {
    /// "today", "yesterday", "3d ago", "5w ago", then a date like "14-Mar-26" (by day);
    /// "shared" when there is no date, which happens only for an artefact shared with you.
    /// `exact` always gives the date, for rows whose title repeats.
    public static func updated(_ day: Day?, today: Day, exact: Bool = false) -> String {
        guard let day else { return "shared" }
        if exact { return shortDate(day) }
        let n = day.days(to: today)
        switch n {
        case ..<1: return "today"
        case 1: return "yesterday"
        case 2..<14: return "\(n)d ago"
        case 14..<63: return "\(n / 7)w ago"
        default: return shortDate(day)
        }
    }

    /// Updated today: the row gets the "new" mark.
    public static func isNew(_ day: Day?, today: Day) -> Bool {
        day.map { $0.days(to: today) <= 0 } ?? false
    }

    /// "just now", "12 min ago", "3h ago", "2d ago": how long since the manifest was synced.
    public static func age(since date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        switch minutes {
        case ..<1: return "just now"
        case 1..<60: return "\(minutes) min ago"
        case 60..<(48 * 60): return "\(minutes / 60)h ago"
        default: return "\(minutes / (24 * 60))d ago"
        }
    }

    static let months = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ]

    /// `14-Mar-26`.
    public static func shortDate(_ day: Day) -> String {
        String(format: "%02d-%@-%02d", day.day, months[day.month - 1], day.year % 100)
    }
}

/// What the menu bar and footer say about the manifest (state is visible, and always true).
public enum Freshness: Equatable, Sendable {
    case fresh
    case stale(age: String)
    case missing
    case unreadable(String)

    public static func of(
        _ result: Result<Manifest, Manifest.ReadError>, now: Date, staleAfterHours: Double
    ) -> Freshness {
        switch result {
        case .failure(.missing): return .missing
        case .failure(let e): return .unreadable(e.description)
        case .success(let m):
            let hours = now.timeIntervalSince(m.syncedAt) / 3600
            return hours > staleAfterHours
                ? .stale(age: Labels.age(since: m.syncedAt, now: now)) : .fresh
        }
    }

    /// True when the menu bar icon should switch to the warning symbol.
    public var needsAttention: Bool { self != .fresh }
}
