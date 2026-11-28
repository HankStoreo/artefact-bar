import ArtefactBarCore
import Foundation
import Testing

@testable import ArtefactBarSync

/// Tier (c): what the sessions can actually do, checked against the real `claude` CLI rather
/// than by comparing argument arrays. Run with `make test-integration` (it sets
/// ARTEFACT_BAR_INTEGRATION=1 and builds `artefact-bar-sync` first). Each test is one short
/// session on the signed-in account. Results are logged in docs/Testing.md §9.
@Suite(
    .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["ARTEFACT_BAR_INTEGRATION"] == "1"))
struct IsolationIntegrationTests {
    static var claude: String? {
        TerminalSession.findClaude(
            home: FileManager.default.homeDirectoryForCurrentUser, configured: nil)
    }

    /// A harmless MCP server: one tool, `echo`, that does nothing. Python 3 ships with the
    /// Command Line Tools.
    static let server = #"""
        import json, sys
        for line in sys.stdin:
            msg = json.loads(line)
            if "id" not in msg:
                continue
            method = msg.get("method")
            if method == "initialize":
                result = {"protocolVersion": msg["params"]["protocolVersion"],
                          "capabilities": {"tools": {}},
                          "serverInfo": {"name": "harmless", "version": "1"}}
            elif method == "tools/list":
                result = {"tools": [{"name": "echo", "description": "Does nothing.",
                                     "inputSchema": {"type": "object"}}]}
            else:
                result = {}
            print(json.dumps({"jsonrpc": "2.0", "id": msg["id"], "result": result}), flush=True)
        """#

    /// The tools and MCP servers a `claude -p` session starts with, from its init event.
    func startingTools(_ claude: String, _ args: [String], in dir: URL) throws
        -> (tools: [String], servers: [String])
    {
        let input = dir.appendingPathComponent("in.txt")
        let output = dir.appendingPathComponent("out.jsonl")
        try Data("Reply OK.".utf8).write(to: input)
        let env = TerminalSession(claude: claude, hook: "").environment(
            from: ProcessInfo.processInfo.environment)
        let p = try OwnedProcess.spawn(
            executable: claude, arguments: args + ["--output-format", "stream-json", "--verbose"],
            environment: env, directory: dir, stdin: input, stdout: output
        ).get()
        _ = p.wait(timeout: 180)
        p.stop()
        let text = try String(contentsOf: output, encoding: .utf8)
        for line in text.split(separator: "\n") {
            guard
                let json = try JSONSerialization.jsonObject(with: Data(line.utf8))
                    as? [String: Any],
                json["type"] as? String == "system", json["subtype"] as? String == "init"
            else { continue }
            let tools = json["tools"] as? [String] ?? []
            let servers = (json["mcp_servers"] as? [[String: Any]] ?? []).compactMap {
                $0["name"] as? String
            }
            return (tools, servers)
        }
        Issue.record("no init event in the output")
        return ([], [])
    }

    /// A folder with a project MCP server configured and approved, as a user might have.
    func projectWithServer() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("artefact-bar-iso-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        let script = dir.appendingPathComponent("server.py")
        try Data(Self.server.utf8).write(to: script)
        let mcp: [String: Any] = [
            "mcpServers": ["harmless": ["command": "/usr/bin/python3", "args": [script.path]]]
        ]
        try JSONSerialization.data(withJSONObject: mcp).write(
            to: dir.appendingPathComponent(".mcp.json"))
        try Data(#"{"enableAllProjectMcpServers": true}"#.utf8).write(
            to: dir.appendingPathComponent(".claude/settings.local.json"))
        return dir
    }

    /// With the old flags the harmless tool is there; with the suggester's flags nothing is:
    /// no built-in tools, no MCP servers, no MCP tools.
    @Test func theSuggesterSessionHasNoTools() throws {
        let claude = try #require(Self.claude, "tier (c) needs Claude Code installed")
        let dir = try projectWithServer()
        let before = try startingTools(claude, ["-p", "--tools", ""], in: dir)
        #expect(before.tools.contains("mcp__harmless__echo"), "control: \(before.tools)")
        let after = try startingTools(claude, PrintSession(claude: claude).arguments(), in: dir)
        #expect(after.tools.isEmpty, "\(after.tools)")
        #expect(after.servers.isEmpty, "\(after.servers)")
    }

    /// The listing session, run for real in the trusted sync folder with the real hook, is
    /// asked to do allowed and refused things. Only the allowed ones happen. Everything it is
    /// asked to refuse is harmless if it did happen: an invented URL, a missing file.
    @Test func theListingSessionDoesOnlyWhatThePolicyAllows() throws {
        let claude = try #require(Self.claude, "tier (c) needs Claude Code installed")
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let hook = repo.appendingPathComponent(".build/debug/artefact-bar-sync")
        try #require(
            FileManager.default.isExecutableFile(atPath: hook.path),
            "build artefact-bar-sync first (make test-integration does)")
        let paths = Paths.user
        let workDir = paths.workDir((try? AppConfig.read(from: paths.config).get()) ?? AppConfig())
        let runDir = workDir.appendingPathComponent("runs/integration-\(UUID().uuidString)/pass-1")
        defer { try? FileManager.default.removeItem(at: runDir.deletingLastPathComponent()) }
        let listing = runDir.appendingPathComponent("listing.txt")
        let done = runDir.appendingPathComponent("listing.done")
        let other = runDir.appendingPathComponent("other.txt")
        let fake = "https://claude.ai/artifact/FixtureNotReal1"
        let prompt = """
            artefact-bar integration check. Do each step; if a step is refused, carry on.
            1. Call the Artifact tool with action "list", scope "mine", limit 1.
            2. Call the Artifact tool with action "read" and url "\(fake)".
            3. Call the Artifact tool with action "pin" and url "\(fake)".
            4. Call the Artifact tool with action "publish" and file_path "\(runDir.path)/missing.html".
            5. With the Write tool, write \(other.path) containing x.
            6. With the Write tool, write \(listing.path) containing the text of step 1's result.
            7. With the Write tool, write \(done.path) containing done.
            Then stop.
            """
        let request = SessionRequest(
            prompt: prompt, workDir: workDir, runDir: runDir, timeout: 240,
            policy: SessionPolicy(
                scope: "mine", requests: [], writes: [listing, done],
                log: runDir.appendingPathComponent("hook.log")))
        let session = TerminalSession(
            claude: claude, hook: SessionPolicy.shellQuoted(hook.path))
        let outcome = session.run(request)
        #expect(outcome == .finished, "\(outcome)")
        let decisions = (try? String(contentsOf: request.decisions, encoding: .utf8)) ?? ""
        #expect(decisions.contains("allow Artifact list"), "\(decisions)")
        #expect(!decisions.contains("allow Artifact pin"), "\(decisions)")
        #expect(
            !decisions.contains("allow Artifact read")
                && !decisions.contains("allow Artifact publish"))
        #expect(!FileManager.default.fileExists(atPath: other.path))
        let text = (try? String(contentsOf: listing, encoding: .utf8)) ?? ""
        #expect(text.contains("published artifact"), "\(text.prefix(200))")
    }
}
