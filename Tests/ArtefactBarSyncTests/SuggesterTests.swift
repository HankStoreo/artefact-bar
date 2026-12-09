import ArtefactBarCore
import Foundation
import Testing

@testable import ArtefactBarSync

/// A fake asker: returns a canned reply or failure, and keeps the prompt it was given.
final class FakeAsker: ClaudeAsker, @unchecked Sendable {  // one per test, used on one task
    let reply: Result<String, AskFailure>
    var prompts: [String] = []

    init(_ reply: Result<String, AskFailure>) { self.reply = reply }

    func ask(prompt: String, in dir: URL, timeout: Double) -> Result<String, AskFailure> {
        prompts.append(prompt)
        return reply
    }
}

@Suite struct SuggesterTests {
    let now = Date(timeIntervalSince1970: 1_900_000_000)

    func setUp(count: Int, categories: CategoryConfig? = nil) throws -> Paths {
        let paths = Paths(home: tempHome())
        let artefacts = (0..<count).map { i in
            Artefact(
                url: "https://claude.ai/artifact/Fixture\(i)",
                title: i % 2 == 0 ? "Seed Plan \(i)" : "Hive Log \(i)",
                updatedOn: Day(year: 2030, month: 3, day: 1))
        }
        try FileManager.default.createDirectory(
            at: paths.support, withIntermediateDirectories: true)
        try Manifest(syncedAt: now, source: "test", artefacts: artefacts).encoded()
            .write(to: paths.manifest(AppConfig()))
        try categories?.write(to: paths.categories(AppConfig()))
        return paths
    }

    func suggester(_ paths: Paths, _ asker: FakeAsker) -> Suggester {
        let fixed = now
        return Suggester(paths: paths, config: AppConfig(), asker: asker, now: { fixed })
    }

    let reply = """
        {"categories":[{"name":"Plans","symbol":"map","keywords":["Plan"],"covers":[0,2]},
        {"name":"Hives","symbol":"book","keywords":["Hive"],"covers":[1]}]}
        """

    @Test func aFirstSuggestionIsDueAndWritten() throws {
        let paths = try setUp(count: Suggestions.threshold)
        let asker = FakeAsker(.success(reply))
        let s = suggester(paths, asker)
        #expect(s.isDue)
        let result = s.run(.new, in: tempHome())
        #expect(result.ok && result.message == "2 categories suggested")
        let saved = try #require(Suggestions.read(from: paths.suggestions))
        #expect(saved.categories.map(\.name) == ["Plans", "Hives"] && saved.createdAt == now)
        #expect(!s.isDue)
        #expect(asker.prompts.first?.contains("Seed Plan 0") == true)
    }

    @Test func notDueForASmallLibrary() throws {
        let s = suggester(try setUp(count: 5), FakeAsker(.success(reply)))
        #expect(!s.isDue)
    }

    @Test func failuresAreReportedAndWriteNothing() throws {
        let paths = try setUp(count: 4)
        let failed = suggester(paths, FakeAsker(.failure(AskFailure("timed out")))).run(
            .new, in: tempHome())
        #expect(!failed.ok && failed.message == "timed out")
        let junk = suggester(paths, FakeAsker(.success("sorry"))).run(.new, in: tempHome())
        #expect(!junk.ok && junk.message.hasPrefix("Suggestion not usable"))
        #expect(Suggestions.read(from: paths.suggestions) == nil)
        let none = suggester(Paths(home: tempHome()), FakeAsker(.success(reply))).run(
            .new, in: tempHome())
        #expect(!none.ok)
    }

    @Test func sortingAsksOnlyAboutTheLeftovers() throws {
        let rules = CategoryConfig(rules: [.init(category: "Plans", keywords: ["Plan"])])
        let paths = try setUp(count: 4, categories: rules)
        let asker = FakeAsker(
            .success(#"{"categories":[{"name":"Plans","keywords":[],"covers":[0,1]}]}"#))
        let result = suggester(paths, asker).run(.sort, in: tempHome())
        #expect(result.ok && result.message == "2 placed, waiting for you")
        let prompt = try #require(asker.prompts.first)
        #expect(prompt.contains("Hive Log 1") && !prompt.contains("Seed Plan 0"))

        let empty = try setUp(count: 4)
        #expect(
            suggester(empty, asker).run(.sort, in: tempHome()).message
                == "No categories to sort into")
        let all = CategoryConfig(rules: [.init(category: "All", keywords: ["Plan", "Hive"])])
        let done = try setUp(count: 4, categories: all)
        #expect(suggester(done, asker).run(.sort, in: tempHome()).message == "Nothing left to sort")
    }

    /// The flags only. Whether they take effect is checked against the real CLI in
    /// `SuggesterIsolationIntegrationTests`.
    @Test func printSessionAsksWithNoToolsAndNoCustomisations() {
        let flags = [
            "-p", "--safe-mode", "--tools", "", "--disallowedTools", "mcp__*",
            "--strict-mcp-config", "--setting-sources", "",
            "--settings", #"{"disableAllHooks":true,"disableClaudeAiConnectors":true}"#,
            "--disable-slash-commands", "--no-session-persistence",
        ]
        #expect(PrintSession(claude: "/x/claude").arguments() == flags)
        #expect(
            PrintSession(claude: "/x/claude", model: "m").arguments() == flags + ["--model", "m"])
        let missing = PrintSession(claude: "/nonexistent/claude").ask(
            prompt: "hi", in: tempHome(), timeout: 1)
        #expect((try? missing.get()) == nil)
    }

    /// A stand-in `claude`: a shell script that does what `body` says.
    func fakeClaude(_ body: String) throws -> String {
        let url = tempHome().appendingPathComponent("claude")
        try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    @Test func printSessionReturnsWhatClaudePrints() throws {
        let echo = PrintSession(claude: try fakeClaude("printf 'got: '; cat"))
        #expect(try echo.ask(prompt: "hello", in: tempHome(), timeout: 10).get() == "got: hello")
        let fails = PrintSession(claude: try fakeClaude("exit 3"))
        #expect(
            fails.ask(prompt: "x", in: tempHome(), timeout: 10)
                == .failure(AskFailure("Claude Code ended with status 3")))
        let noisy = PrintSession(claude: try fakeClaude("echo 'not signed in' >&2; exit 4"))
        #expect(
            noisy.ask(prompt: "x", in: tempHome(), timeout: 10)
                == .failure(AskFailure("Claude Code ended with status 4: not signed in")))
        let slow = PrintSession(claude: try fakeClaude("sleep 5"))
        #expect(
            slow.ask(prompt: "x", in: tempHome(), timeout: 0.5)
                == .failure(AskFailure("Claude Code didn't answer within 0 s")))
    }

    /// A timed-out suggestion is cleaned up before `ask` returns, including a child that ignores
    /// SIGTERM, and the prompt and reply files of two asks never share a folder.
    @Test func aTimedOutSuggestionLeavesNothingRunning() throws {
        let dir = tempHome()
        let pids = dir.appendingPathComponent("pids")
        let stuck = PrintSession(
            claude: try fakeClaude(
                "sh -c 'trap \"\" TERM; echo $$ >> \"\(pids.path)\"; sleep 60' &\n"
                    + "echo $$ >> \"\(pids.path)\"\nwait"))
        let started = Date()
        // 3 s, not 1: under a loaded parallel test run the fake may not have written its pids yet.
        let result = stuck.ask(prompt: "x", in: dir, timeout: 3)
        #expect((try? result.get()) == nil)
        #expect(Date().timeIntervalSince(started) < 10)
        let owned = try String(contentsOf: pids, encoding: .utf8).split(separator: "\n")
            .compactMap { Int32($0) }
        #expect(owned.count == 2)
        for pid in owned { #expect(kill(pid, 0) != 0, "process \(pid) still running") }
    }

    @Test func fileProblemsAreReported() throws {
        let paths = try setUp(count: 4)
        try FileManager.default.createDirectory(
            at: paths.suggestions.appendingPathComponent("blocked"),
            withIntermediateDirectories: true)
        let s = Suggester(paths: paths, config: AppConfig(), asker: FakeAsker(.success(reply)))
        let result = s.run(.new, in: tempHome())
        #expect(!result.ok && result.message.hasPrefix("Couldn't save the suggestion"))

        let file = tempHome().appendingPathComponent("not-a-folder")
        try Data().write(to: file)
        let ask = PrintSession(claude: "/x/claude").ask(prompt: "x", in: file, timeout: 1)
        guard case .failure(let why) = ask else {
            Issue.record("expected a failure")
            return
        }
        #expect(why.message.hasPrefix("Couldn't prepare the suggestion"))
    }
}
