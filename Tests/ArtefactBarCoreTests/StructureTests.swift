import Foundation
import Testing

/// Structure checks over the package's source files: what the core may import, and what the
/// package may depend on. They read the files, not the compiled modules.
@Suite struct StructureTests {
    static var root: URL {
        URL(fileURLWithPath: #filePath)  // Tests/ArtefactBarCoreTests/StructureTests.swift
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    static func text(_ path: String) -> String {
        (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)) ?? ""
    }

    /// The modules a Swift file imports, in any form (`import X`, `@testable import X`,
    /// `import struct X.Y`). Only the module name is kept.
    static func imports(in source: String) -> [String] {
        let kinds = "struct|class|enum|protocol|typealias|func|var|let"
        let pattern = #"^\s*(?:@\w+\s+)*import\s+(?:(?:"# + kinds + #")\s+)?(\w+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        else { return [] }
        let all = NSRange(source.startIndex..., in: source)
        return regex.matches(in: source, range: all).compactMap { match in
            Range(match.range(at: 1), in: source).map { String(source[$0]) }
        }
    }

    static let coreAllowed: Set = ["Foundation"]

    /// The core imports Foundation only: no AppKit, SwiftUI or other framework, and no
    /// other target. File reading and writing stay in the core.
    @Test func coreImportsOnlyFoundation() throws {
        let dir = Self.root.appendingPathComponent("Sources/ArtefactBarCore")
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".swift") }.sorted()
        #expect(!names.isEmpty)
        for name in names {
            let foreign = Self.imports(in: Self.text("Sources/ArtefactBarCore/\(name)"))
                .filter { !Self.coreAllowed.contains($0) }
            #expect(foreign.isEmpty, "\(name) imports \(foreign)")
        }
    }

    /// The check above catches a planted framework import in every form it takes.
    @Test(arguments: [
        ("import AppKit", "AppKit"), ("@testable import SwiftUI", "SwiftUI"),
        ("import struct Darwin.FILE", "Darwin"), ("  import ArtefactBarSync", "ArtefactBarSync"),
        ("import Foundation", "Foundation"),
    ])
    func importsAreFound(line: String, module: String) {
        #expect(Self.imports(in: "// header\n\(line)\n") == [module])
    }

    @Test func commentsAndStringsAreNotImports() {
        #expect(Self.imports(in: "// import AppKit\nlet s = \"import SwiftUI\"\n").isEmpty)
    }

    static let networkAndSecrets = [
        "URLSession", "URLRequest", "NSURLConnection", "SecItem", "import Network",
    ]

    /// The app and the core hold no credential and make no network call. They open
    /// links in the browser and run the bundled sync; only the sync adapter talks to Claude Code.
    @Test(arguments: ["Sources/ArtefactBar", "Sources/ArtefactBarCore"])
    func noNetworkOrKeychainIn(dir: String) throws {
        let names = try FileManager.default.contentsOfDirectory(
            atPath: Self.root.appendingPathComponent(dir).path
        ).filter { $0.hasSuffix(".swift") }
        #expect(!names.isEmpty)
        for name in names {
            let source = Self.text("\(dir)/\(name)")
            let found = Self.networkAndSecrets.filter { source.contains($0) }
            #expect(found.isEmpty, "\(dir)/\(name) uses \(found)")
        }
    }

    /// No third-party packages. A package dependency needs `.package(` in
    /// `Package.swift` and `.product(` in a target; neither may appear.
    @Test func packageDeclaresNoDependencies() {
        let manifest = Self.text("Package.swift")
        #expect(manifest.contains("let package = Package("))
        #expect(!manifest.contains(".package("))
        #expect(!manifest.contains(".product("))
    }

    /// The changelog's newest released version is the version the build script stamps.
    @Test func changelogMatchesTheBuildVersion() throws {
        let script = Self.text("scripts/build-app.sh")
        let version = try #require(
            script.split(separator: "\n").first { $0.hasPrefix("VERSION=") }
                .map { $0.dropFirst("VERSION=".count) })
        let released = Self.text("CHANGELOG.md").split(separator: "\n")
            .first { $0.hasPrefix("## ") && $0.dropFirst(3).first?.isNumber == true }
        #expect(released == "## \(version)")
    }
}
