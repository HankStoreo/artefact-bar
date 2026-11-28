import Foundation
import Testing

@testable import ArtefactBarCore

/// Open history, Recent's merge, the profile, renames, repeated titles and the pin queue.
@Suite struct OpensPinsTests {
    static var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? c.timeZone
        return c
    }

    func at(_ day: Int, _ hour: Int, month: Int = 3) -> Date {
        Self.utc.date(from: DateComponents(year: 2030, month: month, day: day, hour: hour))
            ?? Date()
    }

    func shared(_ id: String, _ title: String) -> Artefact {
        Artefact(
            url: "https://claude.ai/artifact/Fixture\(id)", title: title, updatedOn: nil,
            shared: true)
    }

    func temp(_ name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("artefact-bar-tests-\(UUID().uuidString)/\(name)")
    }

    // MARK: Recent

    @Test func aSharedArtefactOpenedFromThePanelJoinsRecentByWhenItWasOpened() {
        let own = [
            Fx.a("A", "Garden Shed", "2030-03-14"), Fx.a("B", "Bird Table", "2030-03-10"),
            Fx.a("C", "Pond", "2030-02-01"),
        ]
        let s = shared("S", "Footpath Map")
        let order = Sections.recentOrder(
            own: own, shared: [s], opened: [s.url: at(12, 12)], syncedAt: at(14, 8),
            calendar: Self.utc)
        #expect(order.map(\.title) == ["Garden Shed", "Footpath Map", "Bird Table", "Pond"])
    }

    @Test func anythingOpenedSinceTheSyncLeadsRecent() {
        let own = [Fx.a("A", "Garden Shed", "2030-03-14"), Fx.a("C", "Pond", "2030-02-01")]
        let s = shared("S", "Footpath Map")
        let opened = [own[1].url: at(14, 10), s.url: at(14, 9)]
        let order = Sections.recentOrder(
            own: own, shared: [s], opened: opened, syncedAt: at(14, 8), calendar: Self.utc)
        #expect(order.map(\.title) == ["Pond", "Footpath Map", "Garden Shed"])
    }

    @Test func aSharedArtefactOpenedLongAgoGoesLast() {
        let own = [Fx.a("A", "Garden Shed", "2030-03-14")]
        let s = shared("S", "Footpath Map")
        let order = Sections.recentOrder(
            own: own, shared: [s], opened: [s.url: at(1, 9, month: 1)], syncedAt: at(14, 8),
            calendar: Self.utc)
        #expect(order.map(\.title) == ["Garden Shed", "Footpath Map"])
    }

    @Test func recentLeavesOutSharedArtefactsNeverOpenedFromThePanel() {
        let opened = shared("S1", "Footpath Map")
        let never = shared("S2", "Parish Newsletter")
        let sections = Sections.build(
            Fx.artefacts + [opened, never], categoriser: Fx.categoriser,
            opened: [opened.url: at(14, 9)], syncedAt: at(14, 8), calendar: Self.utc)
        let recent = sections.first { $0.kind == .recent }?.artefacts.map(\.title) ?? []
        #expect(recent.first == "Footpath Map" && !recent.contains("Parish Newsletter"))
        #expect(recent.count == Fx.artefacts.count + 1)
    }

    // MARK: Older

    @Test func openingFromThePanelKeepsAnArtefactOutOfOlder() {
        func strategy(_ opened: [String: Date]) -> Section? {
            Sections.build(
                Fx.artefacts, categoriser: Fx.categoriser, today: Fx.today, olderAfterDays: 14,
                opened: opened, calendar: Self.utc
            ).first { $0.kind == .category("Strategy") }
        }
        let pond = "https://claude.ai/artifact/Fixture04"
        #expect(strategy([:])?.older.map(\.title) == ["Roadmap for the Pond"])
        #expect(strategy([pond: at(10, 9)])?.older.isEmpty == true)
        #expect(strategy([pond: at(20, 9, month: 2)])?.older.count == 1)
    }

    // MARK: Profile

    @Test func profileFollowsTheSettingThenOpensThenTheLibrary() {
        let own = Fx.artefacts
        let theirs = (1...9).map { shared("S\($0)", "Shared \($0)") }
        var history = OpenHistory()
        #expect(Profile.resolve("reader", history: history, artefacts: own) == .reader)
        #expect(Profile.resolve("auto", history: history, artefacts: own) == .author)
        #expect(Profile.resolve("auto", history: history, artefacts: own + theirs) == .reader)
        for (i, s) in theirs.enumerated() { history.record(s, at: at(1 + i, 9)) }
        history.record(own[0], at: at(13, 9))
        #expect(Profile.resolve("", history: history, artefacts: own) == .reader)
        for i in 0..<10 { history.record(own[0], at: at(14, i)) }
        #expect(Profile.resolve("auto", history: history, artefacts: own + theirs) == .author)
    }

    @Test func aReaderSeesSharedWithMeBeforeTheCategories() {
        let all = Fx.artefacts + [shared("S1", "Footpath Map")]
        func kinds(_ p: Profile) -> [Section.Kind] {
            Sections.build(all, categoriser: Fx.categoriser, profile: p).map(\.kind)
        }
        #expect(kinds(.reader)[2] == .shared)
        #expect(kinds(.author).last == .shared)
    }

    // MARK: Renames and repeated titles

    @Test func aRenamedArtefactShowsYourNameKeepsItsCategoryAndMatchesBoth() throws {
        var config = Fx.categories
        config.rename("https://claude.ai/artifact/Fixture04", to: "  Pond plan ")
        let c = try Categoriser.make(config).get()
        let strategy = Sections.build(Fx.artefacts, categoriser: c)
            .first { $0.kind == .category("Strategy") }?.artefacts
        let pond = strategy?.first { $0.url.hasSuffix("Fixture04") }
        #expect(pond?.title == "Pond plan" && pond?.originalTitle == "Roadmap for the Pond")
        for q in ["pond plan", "roadmap"] {
            #expect(
                Sections.build(Fx.artefacts, categoriser: c, query: q).contains {
                    $0.artefacts.contains { $0.url.hasSuffix("Fixture04") }
                })
        }
        config.rename("https://claude.ai/artifact/Fixture04", to: " ")
        #expect(config.renamed.isEmpty)
    }

    @Test func renamesWriteAndReadBack() throws {
        let url = temp("categories.json")
        var c = CategoryConfig()
        c.rename("https://claude.ai/artifact/Fixture01", to: "Shed")
        try c.write(to: url)
        #expect(try CategoryConfig.read(from: url).get().renamed.values.first == "Shed")
    }

    @Test func repeatedTitlesShowTheDate() {
        let list = [
            Fx.a("1", "Notes", "2030-03-01"), Fx.a("2", "notes", "2030-02-01"),
            Fx.a("3", "Plan", "2030-03-01"),
        ]
        #expect(Sections.repeatedTitles(list) == ["notes"])
        #expect(Labels.updated(Fx.day("2030-03-12"), today: Fx.today, exact: true) == "12-Mar-30")
        #expect(Labels.updated(nil, today: Fx.today, exact: true) == "shared")
    }

    // MARK: Open history

    @Test func historyKeepsTheLatestOpensAndDropsOldOnes() {
        var h = OpenHistory()
        let a = Fx.artefacts[0]
        let b = Fx.artefacts[1]
        h.record(b, at: at(14, 0).addingTimeInterval(-100 * 86_400))
        for i in 0..<(OpenHistory.keepRecent + 5) {
            h.record(a, at: at(14, 0).addingTimeInterval(Double(i)))
        }
        #expect(h.recent.count == OpenHistory.keepRecent)
        #expect(h.last[a.url] == at(14, 0).addingTimeInterval(Double(OpenHistory.keepRecent + 4)))
        #expect(h.last[b.url] == nil)
    }

    @Test func historyWritesReadsAndShrugsOffABadFile() throws {
        let url = temp("opens.json")
        #expect(OpenHistory.read(from: url) == OpenHistory())
        var h = OpenHistory()
        h.record(shared("S1", "Footpath Map"), at: at(14, 9))
        try h.write(to: url)
        #expect(OpenHistory.read(from: url) == h)
        try Data("{\"schema\": \"something else\"}".utf8).write(to: url)
        #expect(OpenHistory.read(from: url) == OpenHistory())
    }

    // MARK: Pin queue

    @Test func askingAgainForWhatIsListedWithdrawsTheRequest() {
        var q = PinQueue()
        let unpinned = Fx.artefacts[0]
        q.request(unpinned, pin: true, at: at(14, 9))
        #expect(q.waiting(unpinned.url)?.pin == true)
        #expect(q.applied(to: [unpinned]).first?.pinned == true)
        q.request(unpinned, pin: false, at: at(14, 10))
        #expect(q.requests.isEmpty)
        #expect(q.applied(to: [unpinned]) == [unpinned])
    }

    @Test func settleConfirmsRetriesGivesUpAndLeavesNewRequests() {
        let a = Fx.artefacts[0]  // unpinned
        let b = Fx.artefacts[1]  // pinned
        let c = Fx.artefacts[4]  // unpinned
        let gone = Fx.a("X", "Gone", "2030-03-01")
        var q = PinQueue()
        q.request(a, pin: true, at: at(14, 9))
        q.request(b, pin: false, at: at(14, 9))
        q.request(gone, pin: true, at: at(14, 9))
        let tried = q.requests
        q.request(c, pin: true, at: at(14, 10))  // asked for while the sync ran
        var pinnedA = a
        pinnedA.pinned = true
        let outcome = q.settle(tried: tried, listing: [pinnedA, b, c])
        #expect(outcome == PinQueue.Outcome(done: 1, failed: 1))
        #expect(q.requests.map(\.url) == [b.url, c.url])
        #expect(q.waiting(b.url)?.attempts == 1 && q.waiting(c.url)?.attempts == 0)
        for _ in 1..<PinQueue.maxAttempts {
            _ = q.settle(tried: q.requests.filter { $0.url == b.url }, listing: [b])
        }
        #expect(q.requests.map(\.url) == [c.url])
    }

    @Test func queueUpdatesUnderALockAndReadsBack() throws {
        let url = temp("pins.json")
        #expect(PinQueue.read(from: url).requests.isEmpty)
        let count = try PinQueue.update(at: url) { q -> Int in
            q.request(Fx.artefacts[0], pin: true, at: at(14, 9))
            return q.requests.count
        }
        #expect(count == 1)
        #expect(PinQueue.read(from: url).requests.first?.url == Fx.artefacts[0].url)
    }

    @Test func onlyPlainHttpsURLsAreSafeForThePrompt() {
        #expect(
            PinQueue.Request(url: "https://claude.ai/artifact/X", pin: true, requestedAt: .now)
                .isSafe)
        for bad in ["http://x", "https://x\" and", "https://x y", "https://x`", "https://x\\n"] {
            #expect(!PinQueue.Request(url: bad, pin: true, requestedAt: .now).isSafe)
        }
    }
}
