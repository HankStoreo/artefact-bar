import Foundation

@testable import ArtefactBarCore

/// A seeded random generator for property tests. SplitMix64: small, fast and the same on
/// every machine, so a failing case is reproduced by its seed alone. No property library.
struct Seeded: RandomNumberGenerator {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Invented inputs drawn from a `Seeded` generator.
enum Gen {
    /// The seeds every property runs over. A failure message names its seed.
    static let seeds: [UInt64] = Array(1...200)

    static let words = [
        "Pond", "Shed", "Garden", "Bird", "Table", "Roadmap", "Tracker", "Survey", "Recipe",
        "Map", "Strategy", "Bike", "Rack", "Allotment", "Notes", "Plan", "Orchard", "Beehive",
    ]

    static func title(_ r: inout Seeded) -> String {
        (0..<Int.random(in: 1...4, using: &r)).map { _ in words.randomElement(using: &r) ?? "Pond" }
            .joined(separator: " ")
    }

    static func day(_ r: inout Seeded) -> Day {
        Day(
            year: 2030, month: Int.random(in: 1...3, using: &r),
            day: Int.random(in: 1...28, using: &r))
    }

    /// `count` artefacts with unique URLs; some shared (no date), some pinned, some Docs.
    static func artefacts(_ r: inout Seeded, count: Int) -> [Artefact] {
        (0..<count).map { i in
            let shared = Int.random(in: 0..<4, using: &r) == 0
            return Artefact(
                url: "https://claude.ai/artifact/FixtureGen\(i)", title: title(&r),
                updatedOn: shared ? nil : day(&r), pinned: Bool.random(using: &r),
                kind: Int.random(in: 0..<5, using: &r) == 0 ? "Doc" : "web page", shared: shared)
        }
    }

    static func subset<T>(_ items: [T], _ r: inout Seeded, chance: Int) -> [T] {
        items.filter { _ in Int.random(in: 0..<chance, using: &r) == 0 }
    }
}
