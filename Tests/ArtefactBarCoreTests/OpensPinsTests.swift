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
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("artefact-bar-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(name)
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

    /// Once a sync has claimed a pin, unpinning can't just withdraw it (the pin may already be
    /// done): the unpin is kept as a newer request, which the older one's settling leaves alone.
    @Test func aClaimedRequestIsReplacedNotWithdrawn() {
        let a = Fx.artefacts[0]  // unpinned
        var q = PinQueue()
        q.request(a, pin: true, at: at(14, 9))
        let tried = q.claim().claimed
        q.request(a, pin: false, at: at(14, 9))  // the same second
        #expect(q.waiting(a.url)?.pin == false && q.waiting(a.url)?.claimed == false)
        #expect(q.fresh.map(\.url) == [a.url])
        var pinned = a
        pinned.pinned = true
        let outcome = q.settle(tried: tried, listing: [pinned])
        #expect(outcome == PinQueue.Outcome())
        #expect(q.waiting(a.url)?.pin == false)
        // The newer request settles when a pass carries it out.
        let next = q.claim().claimed
        #expect(q.settle(tried: next, listing: [a]) == PinQueue.Outcome(done: 1))
        #expect(q.requests.isEmpty)
    }

    /// Revisions, not times, order the requests: many changes in one second survive a save and
    /// a load in the right order, and the counter never goes back.
    @Test func rapidChangesSurviveSavingAndLoading() throws {
        let url = temp("pins.json")
        let a = Fx.artefacts[0]
        let b = Fx.artefacts[4]
        let second = at(14, 9)
        for (artefact, pin) in [(a, true), (b, true), (a, false), (a, true)] {
            try PinQueue.update(at: url) { $0.request(artefact, pin: pin, at: second) }
        }
        let q = PinQueue.read(from: url)
        #expect(
            q.requests.map(\.url) == [a.url, b.url] || q.requests.map(\.url) == [b.url, a.url])
        let ra = try #require(q.waiting(a.url))
        let rb = try #require(q.waiting(b.url))
        #expect(ra.pin && ra.revision > rb.revision && q.revision == 4)
        #expect(q.schema == PinQueue.schemaV2)
    }

    @Test func aVersionOneQueueStillReads() throws {
        let url = temp("pins.json")
        try Data(
            #"{"requests":[{"url":"https://claude.ai/artifact/FixtureA","pin":true,"requested_at":"2030-03-14T09:00:00Z","attempts":0},{"url":"https://claude.ai/artifact/FixtureB","pin":false,"requested_at":"2030-03-14T09:00:00Z","attempts":1}]}"#
                .utf8
        ).write(to: url)
        let q = PinQueue.read(from: url)
        #expect(q.requests.map(\.revision) == [1, 2] && q.revision == 2)
        #expect(!q.requests[0].claimed && q.requests[1].claimed)
    }

    @Test func aQueueThatCantBeLockedIsLeftAlone() throws {
        let url = temp("pins.json")
        try PinQueue.update(at: url) { $0.request(Fx.artefacts[0], pin: true, at: at(14, 9)) }
        let before = try Data(contentsOf: url)
        // A folder where the lock file goes: the lock can't be taken.
        try FileManager.default.removeItem(at: PinQueue.lockURL(for: url))
        try FileManager.default.createDirectory(
            at: PinQueue.lockURL(for: url), withIntermediateDirectories: true)
        var changed = false
        #expect(throws: PinQueue.UpdateError.self) {
            try PinQueue.update(at: url) { q in
                changed = true
                q.requests = []
            }
        }
        #expect(!changed)
        #expect(try Data(contentsOf: url) == before)
    }

    /// A sync that produced no listing gives its claims back, counting an attempt, so retries
    /// stay bounded and the request stays visible meanwhile.
    @Test func releasedClaimsRetryABoundedNumberOfTimes() {
        var q = PinQueue()
        q.request(Fx.artefacts[0], pin: true, at: at(14, 9))
        for n in 1..<PinQueue.maxAttempts {
            let tried = q.claim().claimed
            #expect(q.release(tried: tried) == PinQueue.Outcome())
            #expect(q.requests.first?.attempts == n && q.fresh.isEmpty)
        }
        let tried = q.claim().claimed
        #expect(q.release(tried: tried) == PinQueue.Outcome(failed: 1))
        #expect(q.requests.isEmpty)
    }

    @Test func unsafeRequestsAreDroppedWhenClaimed() {
        var q = PinQueue(requests: [
            .init(url: "https://x\" and", pin: true, requestedAt: .now, revision: 1),
            .init(url: "https://claude.ai/artifact/X", pin: true, requestedAt: .now, revision: 2),
        ])
        let c = q.claim()
        #expect(c.dropped == 1 && c.claimed.map(\.revision) == [2])
    }
}
