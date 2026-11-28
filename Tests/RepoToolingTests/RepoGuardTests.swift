import Testing

@testable import RepoTooling

@Suite struct RepoGuardTests {
    let existing: Set<String> = [
        "README.md", "docs/Testing.md", "docs/Architecture.md", "Makefile",
    ]

    func check(_ path: String, _ text: String, deny: [String] = []) -> [String] {
        RepoGuard.problems(
            files: [.init(path: path, text: text)], existing: existing, denyTerms: deny)
    }

    @Test func theLicenceMayNameTheCopyrightHolder() {
        let line = "Copyright (c) 2026 Example Holder"
        #expect(check("LICENSE", line, deny: ["holder"]).isEmpty)
        #expect(!check("README.md", line, deny: ["holder"]).isEmpty)
    }

    @Test func resolvesRelativeLinksAndAnchors() {
        #expect(check("README.md", "See [tests](docs/Testing.md#tiers) and [top](#top).").isEmpty)
        #expect(
            check("docs/Testing.md", "Back to [readme](../README.md), [docs](../docs).").isEmpty)
        #expect(
            check("README.md", "[web](https://example.com/a) [mail](mailto:a@example.com)").isEmpty)
    }

    @Test func flagsBrokenAndEscapingLinks() {
        #expect(
            check("README.md", "[gone](docs/Missing.md)").first?.contains("broken link") == true)
        #expect(
            check("README.md", "[out](../Outside.md)").first?.contains("leaves the repo") == true)
    }

    @Test func flagsParentPathsInScriptsAndConfig() {
        #expect(check("Makefile", "\tcp ../shared/x .").first?.contains("outside the repo") == true)
        // Swift sources are not scanned for ../ (string literals in tests need it).
        #expect(check("Sources/A.swift", "let p = \"../x\"").isEmpty)
    }

    @Test func flagsHomePathsAndDenyTerms() {
        let home = "/" + "Users/someone/x"
        #expect(check("README.md", "path \(home)").first?.contains("home-folder") == true)
        #expect(check("README.md", "Built at Example Corp", deny: ["example corp"]).count == 1)
    }

    @Test func honoursTheAllowMarker() {
        let home = "/" + "Users/someone/x"
        #expect(
            check("README.md", "path \(home) <!-- repo-guard: allow, documents the rule -->")
                .isEmpty)
    }
}
