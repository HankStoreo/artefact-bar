import Foundation
import Testing

/// The panel's colours meet WCAG contrast in both themes: 4.5:1 for text, 3:1 for icons and
/// marks. Reads the `dyn(light, dark)` tokens from `Theme.swift`, the only place colours live.
@Suite struct ContrastTests {
    typealias Pair = (light: UInt32, dark: UInt32)

    static var tokens: [String: Pair] {
        let text = StructureTests.text("Sources/ArtefactBar/Theme.swift")
        let pattern = #"static let (\w+) = dyn\(0x([0-9A-Fa-f]{6}), 0x([0-9A-Fa-f]{6})\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [:] }
        var found: [String: Pair] = [:]
        let all = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: all) {
            func part(_ i: Int) -> String {
                Range(match.range(at: i), in: text).map { String(text[$0]) } ?? ""
            }
            found[part(1)] = (
                UInt32(part(2), radix: 16) ?? 0, UInt32(part(3), radix: 16) ?? 0
            )
        }
        return found
    }

    static func luminance(_ v: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let c = Double(v >> shift & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    static func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        let (hi, lo) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
        return (hi + 0.05) / (lo + 0.05)
    }

    func check(_ foregrounds: [String], on backgrounds: [String], atLeast need: Double) {
        let t = Self.tokens
        for fg in foregrounds {
            for bg in backgrounds {
                guard let f = t[fg], let b = t[bg] else {
                    Issue.record("missing token \(fg) or \(bg)")
                    continue
                }
                #expect(Self.ratio(f.light, b.light) >= need, "\(fg) on \(bg), light")
                #expect(Self.ratio(f.dark, b.dark) >= need, "\(fg) on \(bg), dark")
            }
        }
    }

    @Test func textMeetsFourPointFive() {
        let surfaces = ["panel", "ground", "field", "hover", "selected"]
        check(["ink", "inkBody", "inkDim", "inkFaint"], on: surfaces, atLeast: 4.5)
        check(["warn", "alert"], on: ["panel", "ground", "selected"], atLeast: 4.5)
    }

    @Test func iconsAndMarksMeetThree() {
        check(
            ["iconInk"], on: ["panel", "ground", "field", "hover", "selected"], atLeast: 3)
        check(["fresh", "selectedBar"], on: ["panel", "selected"], atLeast: 3)
    }

    @Test func theRatioFunctionKnowsBlackOnWhite() {
        #expect(abs(Self.ratio(0x000000, 0xFFFFFF) - 21) < 0.001)
    }
}
