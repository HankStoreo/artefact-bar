import Foundation
import Testing

@testable import ArtefactBarCore

/// The dot on the menu bar mark: new or updated since the panel last opened.
@Suite struct SeenTests {
    func own(_ id: String, _ day: Int) -> Artefact {
        Artefact(
            url: "https://claude.ai/artifact/Fixture\(id)", title: "Fixture \(id)",
            updatedOn: Day(year: 2030, month: 3, day: day))
    }

    func shared(_ id: String) -> Artefact {
        Artefact(
            url: "https://claude.ai/artifact/Shared\(id)", title: "Shared \(id)", updatedOn: nil,
            shared: true)
    }

    @Test func nothingSeenYetShowsNothing() {
        #expect(!Seen.anyNew(in: [own("A", 1)], since: nil))
        #expect(!Seen.anyNew(in: [own("A", 1)], since: Seen()))
    }

    @Test func sameLibraryShowsNothing() {
        let library = [own("A", 1), shared("B")]
        #expect(!Seen.anyNew(in: library, since: Seen(library)))
    }

    @Test func aNewArtefactShows() {
        let seen = Seen([own("A", 1)])
        #expect(Seen.anyNew(in: [own("A", 1), own("B", 2)], since: seen))
        #expect(Seen.anyNew(in: [own("A", 1), shared("C")], since: seen))
    }

    @Test func anUpdatedArtefactShows() {
        #expect(Seen.anyNew(in: [own("A", 2)], since: Seen([own("A", 1)])))
    }

    @Test func aRemovedArtefactShowsNothing() {
        #expect(!Seen.anyNew(in: [own("A", 1)], since: Seen([own("A", 1), own("B", 1)])))
    }

    @Test func repeatedURLsKeepTheFirst() {
        let seen = Seen([own("A", 1), own("A", 2)])
        #expect(seen.library["https://claude.ai/artifact/FixtureA"] == "2030-03-01")
    }

    @Test func livesNextToTheOtherAppFiles() {
        let paths = Paths(home: URL(fileURLWithPath: "/fixture-home"))
        #expect(paths.seen.lastPathComponent == "seen.json")
        #expect(paths.seen.deletingLastPathComponent() == paths.support)
    }

    @Test func roundTripsThroughAFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("artefact-bar-tests-\(UUID().uuidString)/seen.json")
        let seen = Seen([own("A", 1), shared("B")])
        try seen.write(to: url)
        #expect(Seen.read(from: url) == seen)
        #expect(Seen.read(from: url.appendingPathExtension("missing")) == nil)
    }

    // MARK: The cards' colour while the panel is open (same feature: the mark)

    @Test func markColourReadsHex() throws {
        let c = try JSONDecoder().decode(
            AppConfig.self, from: Data(##"{"mark_colour": "#FF8000"}"##.utf8))
        let rgb = try #require(c.markRGB)
        #expect(rgb.red == 1 && rgb.green == Double(0x80) / 255 && rgb.blue == 0)
        #expect(AppConfig(markColour: "00ff00").markRGB?.green == 1)
    }

    @Test func markColourFallsBackWhenUnsetOrUnreadable() {
        #expect(AppConfig().markRGB == nil)
        for bad in ["", "#FFF", "#GG0000", "orange", "#12345678"] {
            #expect(AppConfig(markColour: bad).markRGB == nil, "\(bad)")
        }
    }
}
