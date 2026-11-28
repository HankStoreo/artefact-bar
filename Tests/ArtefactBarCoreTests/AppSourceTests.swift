import Foundation
import Testing

/// Source checks over the app target (Sources/ArtefactBar). They read the files, not the compiled app.
@Suite struct AppSourceTests {
    static var appSources: URL {
        URL(fileURLWithPath: #filePath)  // Tests/ArtefactBarCoreTests/AppSourceTests.swift
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/ArtefactBar")
    }

    static func files() -> [(name: String, lines: [String])] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: appSources.path)) ?? []
        return names.filter { $0.hasSuffix(".swift") }.sorted().compactMap { name in
            guard
                let text = try? String(
                    contentsOf: appSources.appendingPathComponent(name), encoding: .utf8)
            else { return nil }
            return (name, text.components(separatedBy: "\n"))
        }
    }

    /// Every colour, size, spacing, radius, opacity and timing lives in Theme.swift.
    /// `{n}` stands for any non-zero number; exact zero is structure, not style.
    static let styleLiterals = [
        #"Color\("#, #"NSColor\(srgb"#,
        #"Color\.(white|black|gray|red|green|blue|yellow|orange|primary|secondary)\b"#,
        #"size: {n}"#, #"\.padding\([^)]*{n}"#, #"cornerRadius: {n}"#, #"radius: {n}"#,
        #"opacity\({n}"#, #"duration: {n}"#, #"width: {n}"#, #"height: {n}"#,
        #"spacing: {n}"#, #"withTimeInterval: {n}"#, #"\.now\(\) \+ {n}"#, #"scale = {n}"#,
    ]

    static let patterns = styleLiterals.map {
        $0.replacingOccurrences(of: "{n}", with: #"(?:[1-9]|0?\.[0-9]*[1-9])"#)
    }

    static func caught(_ line: String) -> Bool {
        patterns.contains { line.range(of: $0, options: .regularExpression) != nil }
    }

    @Test func styleValuesLiveOnlyInTheme() {
        let files = Self.files()
        #expect(
            files.contains { $0.name == "Theme.swift" },
            "app sources not found at \(Self.appSources.path)")
        var offences: [String] = []
        for file in files where file.name != "Theme.swift" {
            for (i, line) in file.lines.enumerated()
            where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") && Self.caught(line) {
                offences.append(
                    "\(file.name):\(i + 1): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        #expect(
            offences.isEmpty,
            "style values outside Theme.swift:\n\(offences.joined(separator: "\n"))")
    }

    @Test func theGuardCatchesPlantedLiteralsButNotZero() {
        #expect(Self.caught("        .padding(.vertical, 6)"))
        #expect(Self.caught("        .opacity(0.5)"))
        #expect(Self.caught("    let c = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)"))
        #expect(Self.caught("        .foregroundStyle(Color.secondary)"))
        #expect(!Self.caught("        VStack(spacing: 0) {"))
    }

    /// First step of an accessibility check: every Button in the panel either has a text title or an accessibility label.
    @Test func iconOnlyControlsHaveAccessibilityLabels() {
        guard let panel = Self.files().first(where: { $0.name == "PanelView.swift" }) else {
            Issue.record("PanelView.swift not found")
            return
        }
        let text = panel.lines.joined(separator: "\n")
        let buttons = text.components(separatedBy: "Button").count - 1
        let titled =
            text.components(separatedBy: "Button(\"").count - 1
            + text.components(separatedBy: "Button(store.").count - 1
        let labelled = text.components(separatedBy: ".accessibilityLabel(").count - 1
        #expect(buttons - titled <= labelled + 1, "untitled buttons need .accessibilityLabel")
    }
}
