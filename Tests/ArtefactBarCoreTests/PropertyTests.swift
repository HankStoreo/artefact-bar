import Foundation
import Testing

@testable import ArtefactBarCore

/// The invariants the code relies on, checked over generated inputs (`Support/Generator.swift`)
/// rather than hand-picked examples. Each runs over `Gen.seeds`; a failure names its seed.
@Suite struct PropertyTests {
    // MARK: Listing: every row kept, or the listing refused

    enum Tamper: CaseIterable { case none, dropRow, extraRow, dropLastPage }

    static func row(_ a: Artefact) -> String {
        let pin = a.pinned ? ", pinned" : ""
        if a.shared { return "- (shared, \(a.kind)\(pin)) \(a.title) — \(a.url)" }
        let kind = a.kind == "Doc" ? "Doc" : "web page, not a Doc"
        let day = a.updatedOn.map { " — updated \($0)" } ?? ""
        return "- (mine, \(kind)\(pin)) \(a.title) — \(a.url)\(day)"
    }

    /// The tool's text for `artefacts`, split into pages, optionally tampered with.
    static func listing(_ artefacts: [Artefact], pages: Int, tamper: Tamper) -> String {
        let size = max(1, (artefacts.count + pages - 1) / pages)
        var chunks = stride(from: 0, to: artefacts.count, by: size).map {
            Array(artefacts[$0..<min($0 + size, artefacts.count)])
        }
        var lines: [String] = []
        if tamper == .dropLastPage && chunks.count > 1 { chunks.removeLast() }
        for (i, chunk) in chunks.enumerated() {
            lines.append("\(chunk.count) artifacts, published by you or shared with you:")
            var rows = chunk.map(row)
            if i == 0 && tamper == .dropRow { rows.removeLast() }
            if i == 0 && tamper == .extraRow { rows.append(rows[0]) }
            lines += rows
            let last = i == chunks.count - 1
            if !last || tamper == .dropLastPage {
                lines.append("(More exist: pass `page_token` \"t\(i)\" with the same `scope`.)")
            }
        }
        return lines.joined(separator: "\n")
    }

    @Test(arguments: Gen.seeds)
    func listingKeepsEveryRowOrRefuses(seed: UInt64) {
        var r = Seeded(seed)
        let artefacts = Gen.artefacts(&r, count: Int.random(in: 2...30, using: &r))
        let pages = Int.random(in: 1...3, using: &r)
        let tamper = Tamper.allCases.randomElement(using: &r) ?? .none
        let result = Listing.parse(Self.listing(artefacts, pages: pages, tamper: tamper))
        if tamper == .none {
            #expect((try? result.get()) == artefacts, "seed \(seed)")
        } else {
            #expect((try? result.get()) == nil, "seed \(seed): \(tamper) was accepted")
        }
    }

    // MARK: Sections: each artefact has one home

    @Test(arguments: Gen.seeds)
    func sectionsPlaceEachArtefactOnce(seed: UInt64) throws {
        var r = Seeded(seed)
        let artefacts = Gen.artefacts(&r, count: Int.random(in: 0...40, using: &r))
        let names = ["Trackers", "Plans", "Garden", "Notes"]
        let rules = Gen.subset(names, &r, chance: 2).map {
            CategoryConfig.Rule(
                category: $0, keywords: [Gen.words[0]] + Gen.subset(Gen.words, &r, chance: 6))
        }
        var overrides: [String: String] = [:]
        for a in Gen.subset(artefacts, &r, chance: 8) {
            overrides[a.url] = names.randomElement(using: &r)
        }
        let config = CategoryConfig(
            rules: rules, overrides: overrides,
            hidden: Gen.subset(artefacts, &r, chance: 8).map(\.url),
            renamed: Dictionary(
                Gen.subset(artefacts, &r, chance: 8).map { ($0.url, "Renamed \($0.title)") },
                uniquingKeysWith: { a, _ in a }))
        let categoriser = try Categoriser.make(config).get()
        var opened: [String: Date] = [:]
        for a in Gen.subset(artefacts, &r, chance: 3) {
            opened[a.url] = Fx.now.addingTimeInterval(
                -Double(Int.random(in: 0...3_000_000, using: &r)))
        }
        let recentCount = Int.random(in: 1...12, using: &r)
        let sections = Sections.build(
            artefacts, categoriser: categoriser, recentCount: recentCount,
            orderedByOpening: Bool.random(using: &r), today: Fx.today,
            olderAfterDays: [0, 14].randomElement(using: &r) ?? 14, opened: opened,
            syncedAt: Fx.now, calendar: Calendar(identifier: .gregorian),
            profile: Profile.allCases.randomElement(using: &r) ?? .author,
            includeShared: Bool.random(using: &r))

        func urls(_ s: Section) -> [String] { (s.artefacts + s.older).map(\.url) }
        let home = sections.filter { $0.kind != .pinned && $0.kind != .recent }.flatMap(urls)
        let recent = sections.filter { $0.kind == .recent }.flatMap(urls)
        let pinned = sections.filter { $0.kind == .pinned }.flatMap(urls)
        let hidden = Set(config.hidden)

        #expect(home.count == Set(home).count, "seed \(seed): an artefact has two homes")
        for a in artefacts {
            #expect(
                home.contains(a.url) || recent.contains(a.url), "seed \(seed): \(a.url) is lost")
        }
        #expect(Set(pinned) == Set(artefacts.filter(\.pinned).map(\.url)), "seed \(seed)")
        #expect(recent.count == Set(recent).count && recent.count <= recentCount, "seed \(seed)")
        let outsideHidden = sections.filter { $0.kind != .hidden && $0.kind != .pinned }
            .flatMap(urls)
        #expect(hidden.isDisjoint(with: outsideHidden), "seed \(seed): a hidden artefact shows")
    }

    // MARK: Suggestions: each title placed at most once, whatever the reply says

    @Test(arguments: Gen.seeds)
    func suggestionsPlaceEachTitleAtMostOnce(seed: UInt64) throws {
        var r = Seeded(seed)
        let artefacts = Gen.artefacts(&r, count: Int.random(in: 1...30, using: &r))
        let mode: Suggestions.Mode = Bool.random(using: &r) ? .new : .sort
        let existing = ["Trackers", "Plans", "Garden"]
        let candidates =
            existing + [
                "Recent", "Hidden", "garden", "A name far too long to be shown", "", "Pond",
            ]
        let items = (0..<Int.random(in: 0...9, using: &r)).map { _ in
            let covers = (0..<Int.random(in: 0...8, using: &r)).map { _ in
                Int.random(in: -2...(artefacts.count + 2), using: &r)
            }
            let item: [String: Any] = [
                "name": candidates.randomElement(using: &r) ?? "",
                "symbol": ["folder", "hammer", "not-a-symbol"].randomElement(using: &r) ?? "",
                "keywords": Gen.subset(Gen.words, &r, chance: 5),
                "covers": covers,
            ]
            return item
        }
        let json = try JSONSerialization.data(withJSONObject: ["categories": items])
        let reply = "Here you are: " + String(decoding: json, as: UTF8.self)
        let result = Suggestions.parse(
            reply, mode: mode, artefacts: artefacts, existing: existing, at: Fx.now)

        guard case .success(let s) = result else {
            if mode == .new && items.count > Suggestions.maxCategories { return }
            if case .failure(.empty) = result { return }
            Issue.record("seed \(seed): refused \(result)")
            return
        }
        let placed = s.categories.flatMap(\.urls)
        let known = Set(artefacts.map(\.url))
        #expect(placed.count == Set(placed).count, "seed \(seed): a title placed twice")
        #expect(Set(placed).isSubset(of: known), "seed \(seed): an unknown artefact placed")
        #expect(s.placedCount == placed.count, "seed \(seed)")
        let keys = s.categories.map { $0.name.lowercased() }
        #expect(keys.count == Set(keys).count, "seed \(seed): duplicate names")
        #expect(s.categories.count <= Suggestions.maxCategories || mode == .sort, "seed \(seed)")
        for c in s.categories {
            #expect(!c.name.isEmpty && c.name.count <= Suggestions.maxNameLength, "seed \(seed)")
            #expect(!Suggestions.reserved.contains(c.name.lowercased()), "seed \(seed)")
            #expect(Suggestions.symbols.contains(c.symbol), "seed \(seed): \(c.symbol)")
            if mode == .sort { #expect(existing.contains(c.name), "seed \(seed)") }
        }
    }

    // MARK: Manifest: what is written reads back the same

    @Test(arguments: Gen.seeds)
    func manifestRoundTrips(seed: UInt64) throws {
        var r = Seeded(seed)
        let manifest = Manifest(
            syncedAt: Date(
                timeIntervalSince1970: Double(Int.random(in: 0...2_000_000_000, using: &r))),
            source: ["claude-code", "hand"].randomElement(using: &r) ?? "hand",
            artefacts: Gen.artefacts(&r, count: Int.random(in: 0...30, using: &r)),
            order: Bool.random(using: &r) ? Manifest.openedOrder : nil)
        let again = Manifest.decode(try manifest.encoded())
        #expect((try? again.get()) == manifest, "seed \(seed): \(again)")
    }
}
