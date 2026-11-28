import Foundation

@testable import ArtefactBarCore

/// Invented fixtures only: made-up titles, made-up artefact IDs, fixed dates.
enum Fx {
    static func day(_ s: String) -> Day {
        guard let d = Day(s) else { fatalError("bad fixture day \(s)") }
        return d
    }

    static func a(
        _ id: String, _ title: String, _ updated: String, pinned: Bool = false,
        kind: String = "web page"
    ) -> Artefact {
        Artefact(
            url: "https://claude.ai/artifact/Fixture\(id)", title: title, updatedOn: day(updated),
            pinned: pinned, kind: kind)
    }

    static let today = day("2030-03-14")
    static let now: Date = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? c.timeZone
        return c.date(from: DateComponents(year: 2030, month: 3, day: 14, hour: 12)) ?? Date()
    }()

    static let artefacts = [
        a("01", "Build Tracker - Garden Shed", "2030-03-14"),
        a("02", "Build Tracker - Bird Table", "2030-03-10", pinned: true),
        a("03", "Allotment Strategy 2031", "2030-03-13", pinned: true),
        a("04", "Roadmap for the Pond", "2030-02-01"),
        a("05", "Recipe Cards", "2030-03-12", kind: "Doc"),
        a("06", "Zebra Crossing Survey", "2030-03-14", pinned: true),
        a("07", "Bike Rack Mockup", "2029-12-25"),
    ]

    static let categories = CategoryConfig(
        rules: [
            .init(category: "Build Trackers", match: "^Build Tracker", symbol: "hammer"),
            .init(category: "Strategy", match: "Strategy|Roadmap", symbol: "map"),
        ],
        overrides: ["https://claude.ai/artifact/Fixture07": "Prototypes"])

    static var categoriser: Categoriser {
        guard case .success(let c) = Categoriser.make(categories) else {
            fatalError("fixture rules")
        }
        return c
    }
}
