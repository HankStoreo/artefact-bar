import Foundation

/// The category config (`categories.json`): ordered title rules, per-URL
/// overrides, the URLs you have hidden, your own names for artefacts and symbols
/// chosen in the panel. The app edits all of it from the panel's menus.
public struct CategoryConfig: Equatable, Sendable, Codable {
    public static let schemaV2 = "artefact-bar.categories.v2"
    /// Section names a new category may not take, lower-cased.
    public static let reservedNames: Set<String> = [
        "uncategorised", "all yours", "shared with me", "hidden", "pinned", "recent", "older",
    ]

    public struct Rule: Equatable, Sendable, Codable {
        public var category: String
        /// Case-insensitive regular expression, matched anywhere in the title. For hand editing.
        public var match: String?
        /// Plain words or phrases, any of which in the title matches, ignoring case.
        public var keywords: [String]?
        /// SF Symbol name for the category's rows and heading.
        public var symbol: String?

        public init(category: String, match: String, symbol: String? = nil) {
            self.category = category
            self.match = match
            self.symbol = symbol
        }

        public init(category: String, keywords: [String], symbol: String? = nil) {
            self.category = category
            self.keywords = keywords
            self.symbol = symbol
        }

        /// The regular expression this rule matches with: `match`, or the keywords escaped.
        public var pattern: String {
            if let match { return match }
            return (keywords ?? []).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.map(NSRegularExpression.escapedPattern(for:))
                .joined(separator: "|")
        }
    }

    public var rules: [Rule]
    /// URL → category name, for anything the rules miss or get wrong.
    public var overrides: [String: String]
    /// URLs kept out of every section except Pinned and Hidden.
    public var hidden: [String]
    /// URL → the name the panel shows instead of the listing's title.
    public var renamed: [String: String]
    /// Category → SF Symbol chosen in the panel; wins over a rule's `symbol`.
    public var symbols: [String: String]
    /// `artefact-bar.categories.v2` once written by the app; absent in a v1 file, which still reads.
    public var schema: String?

    public init(
        rules: [Rule] = [], overrides: [String: String] = [:], hidden: [String] = [],
        renamed: [String: String] = [:], symbols: [String: String] = [:]
    ) {
        self.rules = rules
        self.overrides = overrides
        self.hidden = hidden
        self.renamed = renamed
        self.symbols = symbols
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = try c.decodeIfPresent([Rule].self, forKey: .rules) ?? []
        overrides = try c.decodeIfPresent([String: String].self, forKey: .overrides) ?? [:]
        hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? []
        renamed = try c.decodeIfPresent([String: String].self, forKey: .renamed) ?? [:]
        symbols = try c.decodeIfPresent([String: String].self, forKey: .symbols) ?? [:]
        schema = try c.decodeIfPresent(String.self, forKey: .schema)
    }

    /// Every category name the file knows: from rules, overrides and symbols.
    public var categoryNames: Set<String> {
        Set(rules.map(\.category)).union(overrides.values).union(symbols.keys)
    }

    /// True when the file defines no category at all.
    public var isEmptyOfCategories: Bool { rules.isEmpty && overrides.isEmpty }

    /// Renames a category in its rules, overrides and symbol. Renaming to a name that already
    /// exists merges the two: both sets of rules and overrides then name it.
    public mutating func renameCategory(_ old: String, to new: String) {
        let name = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != old else { return }
        for i in rules.indices where rules[i].category == old { rules[i].category = name }
        for (url, c) in overrides where c == old { overrides[url] = name }
        if let s = symbols.removeValue(forKey: old), symbols[name] == nil { symbols[name] = s }
    }

    /// Deletes a category: its rules, overrides and symbol go, so its artefacts fall back to the
    /// other rules or Uncategorised.
    public mutating func deleteCategory(_ name: String) {
        rules.removeAll { $0.category == name }
        overrides = overrides.filter { $0.value != name }
        symbols[name] = nil
    }

    public mutating func setSymbol(_ symbol: String, for category: String) {
        symbols[category] = symbol
    }

    /// Puts `url` in `category` by override; nil removes the override, so the rules decide again.
    public mutating func move(_ url: String, to category: String?) {
        overrides[url] = category
    }

    public mutating func setHidden(_ url: String, _ hide: Bool) {
        hidden.removeAll { $0 == url }
        if hide { hidden.append(url) }
        hidden.sort()
    }

    /// Shows `url` as `name`. Nil, or a blank name, goes back to the listing's title.
    public mutating func rename(_ url: String, to name: String?) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        renamed[url] = trimmed.isEmpty ? nil : trimmed
    }

    /// Readable JSON with sorted keys, written atomically so the app never reads half a file.
    public func write(to url: URL) throws {
        var copy = self
        copy.schema = Self.schemaV2
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(copy).write(to: url, options: .atomic)
    }

    public static func decode(_ data: Data) -> Result<CategoryConfig, CategoryError> {
        let config: CategoryConfig
        do {
            config = try JSONDecoder().decode(CategoryConfig.self, from: data)
        } catch {
            return .failure(.unreadable(Manifest.describe(error)))
        }
        if let schema = config.schema, schema != schemaV2 {
            return .failure(.unreadable("unknown schema \(schema)"))
        }
        return Categoriser.make(config).map { _ in config }
    }

    /// Reads `url`; a missing file means no categories, which is fine.
    public static func read(from url: URL) -> Result<CategoryConfig, CategoryError> {
        guard let data = FileManager.default.contents(atPath: url.path) else {
            return .success(CategoryConfig())
        }
        return decode(data)
    }
}

public enum CategoryError: Error, Equatable, CustomStringConvertible {
    case unreadable(String)
    case badPattern(category: String, pattern: String)

    public var description: String {
        switch self {
        case .unreadable(let why): "Categories can't be read: \(why)"
        case .badPattern(let c, let p): "Category \(c) has an invalid pattern: \(p)"
        }
    }
}

/// Assigns categories. An override wins; otherwise the first rule whose pattern matches the title.
public struct Categoriser: Sendable {
    public static let uncategorised = "Uncategorised"
    /// No rules: everything is Uncategorised.
    public static let none = Categoriser(compiled: [], overrides: [:], hidden: [], renamed: [:])

    struct Compiled: @unchecked Sendable {  // NSRegularExpression is immutable once built
        let rule: CategoryConfig.Rule
        let regex: NSRegularExpression
    }

    let rules: [Compiled]
    let overrides: [String: String]
    let hidden: Set<String>
    let renamed: [String: String]

    /// Category names in rule order (first appearance), then override-only names. The panel sorts them A to Z.
    public let order: [String]
    let symbols: [String: String]

    public static func make(_ config: CategoryConfig) -> Result<Categoriser, CategoryError> {
        var compiled: [Compiled] = []
        for rule in config.rules {
            let pattern = rule.pattern
            guard !pattern.isEmpty,
                let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            else { return .failure(.badPattern(category: rule.category, pattern: pattern)) }
            compiled.append(Compiled(rule: rule, regex: regex))
        }
        return .success(
            Categoriser(
                compiled: compiled, overrides: config.overrides, hidden: Set(config.hidden),
                renamed: config.renamed, chosenSymbols: config.symbols)
        )
    }

    init(
        compiled: [Compiled], overrides: [String: String], hidden: Set<String>,
        renamed: [String: String], chosenSymbols: [String: String] = [:]
    ) {
        rules = compiled
        self.overrides = overrides
        self.hidden = hidden
        self.renamed = renamed
        var order: [String] = []
        var symbols: [String: String] = [:]
        for c in compiled where !order.contains(c.rule.category) {
            order.append(c.rule.category)
            if let s = c.rule.symbol { symbols[c.rule.category] = s }
        }
        for name in overrides.values.sorted() where !order.contains(name) { order.append(name) }
        self.order = order
        self.symbols = symbols.merging(chosenSymbols) { _, chosen in chosen }
    }

    /// Rules match the listing's title, not your name for it, so renaming never moves an artefact.
    public func category(for a: Artefact) -> String {
        if let name = overrides[a.url] { return name }
        return ruleCategory(for: a) ?? Self.uncategorised
    }

    /// The first rule's category that matches the listed title, if any.
    public func ruleCategory(for a: Artefact) -> String? {
        let title = a.originalTitle ?? a.title
        let range = NSRange(title.startIndex..., in: title)
        return rules.first { $0.regex.firstMatch(in: title, range: range) != nil }?.rule.category
    }

    /// The category an artefact shows under, or nil for a shared one that stays in *Shared with
    /// me*: shared artefacts join a category by override, or by rule when `includeShared` is on.
    public func placement(for a: Artefact, includeShared: Bool) -> String? {
        guard a.shared else { return category(for: a) }
        if let name = overrides[a.url] { return name }
        return includeShared ? ruleCategory(for: a) : nil
    }

    /// `a` as the panel shows it: under your name for it, with the listing's title kept aside.
    public func displayed(_ a: Artefact) -> Artefact {
        guard let name = renamed[a.url], name != a.title else { return a }
        var a = a
        a.originalTitle = a.title
        a.title = name
        return a
    }

    public func symbol(for category: String) -> String? { symbols[category] }

    public func isHidden(_ a: Artefact) -> Bool { hidden.contains(a.url) }

    /// Every category name except Uncategorised, A to Z: the choices for "Move to category".
    public var names: [String] {
        Set(order).subtracting([Self.uncategorised])
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
