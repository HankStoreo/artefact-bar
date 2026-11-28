import ArtefactBarCore
import Foundation
import Testing

@testable import ArtefactBarSync

/// A local shell script standing in for a program. Tier (b): no network, no Claude.
func script(_ body: String, named name: String = "stub", in dir: URL = tempHome()) throws -> URL {
    let url = dir.appendingPathComponent(name)
    try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}

func alive(_ pid: pid_t) -> Bool {
    // Signal 0 checks existence; a zombie (exited, not yet reaped by launchd) counts as gone.
    guard kill(pid, 0) == 0 else { return false }
    return OwnedProcess.snapshot().first { $0.pid == pid }?.zombie == false
}

/// Waits briefly for the stubs to write their process IDs.
func pids(in file: URL, count: Int) -> [pid_t] {
    for _ in 0..<100 {
        let ids = ((try? String(contentsOf: file, encoding: .utf8)) ?? "")
            .split(separator: "\n").compactMap { pid_t($0) }
        if ids.count >= count { return ids }
        Thread.sleep(forTimeInterval: 0.05)
    }
    return []
}

/// Body for a stand-in that starts a child ignoring SIGTERM, which starts a grandchild (also
/// ignoring it), records all three process IDs, then waits.
func stubbornTree(_ pidFile: URL) -> String {
    let f = pidFile.path
    return """
        echo $$ >> "\(f)"
        sh -c 'trap "" TERM; sleep 60 & echo $! >> "\(f)"; echo $$ >> "\(f)"; wait' &
        trap "" TERM
        wait
        """
}

@Suite struct OwnedProcessTests {
    /// Every owned process exits, including ones that ignore SIGTERM; an unrelated process
    /// started by the test survives; cleanup is bounded.
    @Test func stopsTheWholeTreeAndNothingElse() throws {
        let dir = tempHome()
        let pidFile = dir.appendingPathComponent("pids")
        let sentinel = Process()
        sentinel.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sentinel.arguments = ["60"]
        try sentinel.run()
        defer { sentinel.terminate() }

        let stub = try script(stubbornTree(pidFile), in: dir)
        let p = try OwnedProcess.spawn(
            executable: stub.path, arguments: [], environment: ["PATH": "/usr/bin:/bin"],
            directory: dir
        ).get()
        let tree = pids(in: pidFile, count: 3)
        try #require(tree.count == 3, "the stub didn't start its tree")
        #expect(p.wait(timeout: 0.5) == .timedOut)
        let started = Date()
        let cleanup = p.stop(grace: 1)
        #expect(Date().timeIntervalSince(started) < 8)
        #expect(cleanup.complete)
        #expect(Set(tree).isSubset(of: Set(cleanup.owned)))
        #expect(!cleanup.forced.isEmpty)  // the TERM-ignoring ones needed SIGKILL
        for pid in tree { #expect(!alive(pid), "process \(pid) still running") }
        #expect(alive(sentinel.processIdentifier))
        #expect(!p.isRunning)
    }

    @Test func reportsExitStatusAndStartFailures() throws {
        let p = try OwnedProcess.spawn(
            executable: try script("exit 7").path, arguments: [], environment: [:],
            directory: tempHome()
        ).get()
        #expect(p.wait(timeout: 10, poll: 0.05) == .exited(7))
        #expect(p.stop().complete)
        guard
            case .failure = OwnedProcess.spawn(
                executable: "/nonexistent/x", arguments: [], environment: [:],
                directory: tempHome())
        else {
            Issue.record("expected a start failure")
            return
        }
    }

    /// A child left behind after its parent exited normally is still found and stopped.
    @Test func findsLeftoversAfterTheParentExits() throws {
        let dir = tempHome()
        let pidFile = dir.appendingPathComponent("pids")
        let stub = try script(
            "sh -c 'trap \"\" TERM; echo $$ >> \"\(pidFile.path)\"; exec sleep 60' &\n"
                + "sleep 0.3\nexit 0", in: dir)
        let p = try OwnedProcess.spawn(
            executable: stub.path, arguments: [], environment: ["PATH": "/usr/bin:/bin"],
            directory: dir
        ).get()
        let left = pids(in: pidFile, count: 1)
        try #require(left.count == 1)
        #expect(p.wait(timeout: 10, poll: 0.05) == .exited(0))
        #expect(alive(left[0]))
        #expect(p.stop(grace: 0.5).complete)
        #expect(!alive(left[0]))
    }
}

@Suite struct SessionPolicyTests {
    let policy = SessionPolicy(
        scope: "all",
        pins: [.init(action: "pin", url: "https://claude.ai/artifact/FixtureA")],
        writes: ["/work/runs/r1/pass-1/listing.txt", "/work/runs/r1/pass-1/listing.done"])

    func call(_ tool: String, _ input: [String: JSONValue]) -> SessionPolicy.ToolCall {
        .init(toolName: tool, toolInput: input)
    }

    @Test func allowsOnlyWhatTheSyncNeeds() {
        let allowed = [
            call("ToolSearch", ["query": .string("select:Artifact")]),
            call(
                "Artifact",
                ["action": .string("list"), "scope": .string("all"), "limit": .number(200)]),
            call(
                "Artifact",
                ["action": .string("list"), "scope": .string("all"), "page_token": .string("t")]),
            call(
                "Artifact",
                ["action": .string("pin"), "url": .string("https://claude.ai/artifact/FixtureA")]),
            call(
                "Write",
                ["file_path": .string("/work/runs/r1/pass-1/listing.txt"), "content": .string("x")]),
            call(
                "Write",
                [
                    "file_path": .string("/work/runs/r1/pass-1/listing.done"),
                    "content": .string("done"),
                ]),
        ]
        for c in allowed { #expect(policy.decide(c).allow, "\(c)") }
    }

    @Test func refusesEverythingElse() {
        let refused = [
            // Other Artifact actions.
            call("Artifact", ["action": .string("publish"), "file_path": .string("/tmp/x.html")]),
            call(
                "Artifact",
                [
                    "action": .string("delete"),
                    "url": .string("https://claude.ai/artifact/FixtureA"),
                ]),
            call(
                "Artifact",
                ["action": .string("read"), "url": .string("https://claude.ai/artifact/FixtureA")]),
            call(
                "Artifact",
                ["action": .string("open"), "url": .string("https://claude.ai/artifact/FixtureA")]),
            call("Artifact", [:]),
            // A pin nobody asked for, or the opposite of the one asked for.
            call(
                "Artifact",
                ["action": .string("pin"), "url": .string("https://claude.ai/artifact/FixtureB")]),
            call(
                "Artifact",
                ["action": .string("unpin"), "url": .string("https://claude.ai/artifact/FixtureA")]),
            call(
                "Artifact",
                [
                    "action": .string("pin"), "url": .string("https://claude.ai/artifact/FixtureA"),
                    "pin": .bool(true),
                ]),
            // A list in another scope, or with other parameters.
            call("Artifact", ["action": .string("list"), "scope": .string("shared")]),
            call(
                "Artifact",
                ["action": .string("list"), "scope": .string("all"), "type": .string("Slides")]),
            // Writes anywhere else, including by path tricks.
            call("Write", ["file_path": .string("/work/runs/r1/pass-1/other.txt")]),
            call("Write", ["file_path": .string("/work/runs/r1/pass-1/../pass-1/listing.txt")]),
            call("Write", ["file_path": .string("/work/.claude/settings.json")]),
            call("Edit", ["file_path": .string("/work/runs/r1/pass-1/listing.txt")]),
            call("Bash", ["command": .string("echo hi")]),
            call("Read", ["file_path": .string("/etc/hosts")]),
            call("mcp__server__tool", [:]),
        ]
        for c in refused { #expect(!policy.decide(c).allow, "\(c)") }
    }

    /// The hook's own input and output, as Claude Code passes and reads them; unreadable input
    /// or policy is refused with exit code 2.
    @Test func hookAnswersInClaudeCodesFormat() throws {
        let dir = tempHome()
        let file = dir.appendingPathComponent("policy.json")
        try JSONEncoder().encode(
            SessionPolicy(
                scope: "all", pins: [], writes: [],
                log: dir.appendingPathComponent("hook.log").path)
        ).write(to: file)
        let deny = SessionPolicy.hook(
            policyFile: file,
            input: Data(
                #"{"tool_name":"Artifact","tool_input":{"action":"publish"},"cwd":"/x"}"#.utf8))
        #expect(deny.exitCode == 0)
        #expect(deny.output.contains(#""permissionDecision":"deny""#))
        #expect(deny.output.contains(#""hookEventName":"PreToolUse""#))
        let allow = SessionPolicy.hook(
            policyFile: file,
            input: Data(
                #"{"tool_name":"Artifact","tool_input":{"action":"list","scope":"all"}}"#.utf8))
        #expect(allow.output.contains(#""permissionDecision":"allow""#))
        #expect(SessionPolicy.hook(policyFile: file, input: Data("junk".utf8)).exitCode == 2)
        #expect(
            SessionPolicy.hook(policyFile: dir.appendingPathComponent("none"), input: Data())
                .exitCode
                == 2)
        let log = try String(contentsOf: dir.appendingPathComponent("hook.log"), encoding: .utf8)
        #expect(log.contains("deny Artifact publish") && log.contains("allow Artifact list"))
    }

    /// Inputs of every JSON shape decode; anything but the expected strings is refused.
    @Test func oddInputsAreReadAndRefused() throws {
        let call = try JSONDecoder().decode(
            SessionPolicy.ToolCall.self,
            from: Data(
                #"{"tool_name":"Write","tool_input":{"file_path":null,"n":1,"b":true,"a":[1],"o":{}}}"#
                    .utf8))
        #expect(call.toolInput["file_path"] == .null && call.toolInput["n"] == .number(1))
        #expect(call.toolInput["b"] == .bool(true) && call.toolInput["a"] == .other)
        #expect(!policy.decide(call).allow)
        let noInput = try JSONDecoder().decode(
            SessionPolicy.ToolCall.self, from: Data(#"{"tool_name":"ToolSearch"}"#.utf8))
        #expect(policy.decide(noInput).allow)
    }

    @Test func aHookWithoutALogStillAnswers() throws {
        let file = tempHome().appendingPathComponent("policy.json")
        try JSONEncoder().encode(SessionPolicy(scope: "all", pins: [], writes: [])).write(to: file)
        let odd = SessionPolicy.hook(
            policyFile: file,
            input: Data(#"{"tool_name":"Artifact","tool_input":{"action":1}}"#.utf8))
        #expect(odd.exitCode == 0 && odd.output.contains(#""permissionDecision":"deny""#))
    }

    @Test func shellQuotingSurvivesAwkwardPaths() throws {
        let dir = tempHome().appendingPathComponent("it's a & <dir>")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = dir.appendingPathComponent("out")
        let p = try OwnedProcess.spawn(
            executable: "/bin/sh",
            arguments: [
                "-c",
                "printf %s " + SessionPolicy.shellQuoted(dir.path) + " > "
                    + SessionPolicy.shellQuoted(out.path),
            ],
            environment: [:], directory: tempHome()
        ).get()
        #expect(p.wait(timeout: 10, poll: 0.05) == .exited(0))
        #expect(try String(contentsOf: out, encoding: .utf8) == dir.path)
    }
}

@Suite struct TerminalSessionTests {
    func request(_ dir: URL, pins: [SessionPolicy.PinAction] = [], timeout: Double = 10)
        -> SessionRequest
    {
        let run = dir.appendingPathComponent("runs/r1/pass-1")
        return SessionRequest(
            prompt: "P", workDir: dir, runDir: run, timeout: timeout,
            policy: SessionPolicy(
                scope: "all", pins: pins,
                writes: [
                    run.appendingPathComponent("listing.txt").path,
                    run.appendingPathComponent("listing.done").path,
                ]))
    }

    /// A hook stand-in that answers as the real one does for the two checks the session makes.
    func fakeHook(in dir: URL) throws -> String {
        let hook = try script(
            #"""
            input=$(cat)
            case "$input" in
              *publish*) echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny"}}' ;;
              *) echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow"}}' ;;
            esac
            """#, named: "hook", in: dir)
        return SessionPolicy.shellQuoted(hook.path)
    }

    /// The flags only; the effective behaviour of the same flags against the real CLI is
    /// checked by `ListingSessionIntegrationTests`.
    @Test func commandLineDeniesWhatTheSyncNeverUses() {
        let t = TerminalSession(claude: "/opt/tools/claude", model: "haiku", hook: "'/opt/hook'")
        let r = request(URL(fileURLWithPath: "/tmp/work"))
        let args = t.arguments(r)
        #expect(
            args == [
                "-q", "/tmp/work/runs/r1/pass-1/session.log", "/opt/tools/claude", "P",
                "--permission-mode", "default",
                "--strict-mcp-config",
                "--setting-sources", "",
                "--settings", "/tmp/work/runs/r1/pass-1/settings.json",
                "--disable-slash-commands",
                "--disallowedTools",
                "Bash Edit NotebookEdit WebFetch WebSearch Agent mcp__* "
                    + "Artifact(action:publish) Artifact(action:delete) Artifact(action:read) "
                    + "Artifact(action:open) Artifact(action:quickstart) "
                    + "Artifact(action:pin) Artifact(action:unpin)",
                "--model", "haiku",
            ])
        #expect(!args.contains("--allowedTools"))
        // With pin changes to make, pin and unpin are left to the hook.
        let withPins = t.arguments(
            request(
                URL(fileURLWithPath: "/tmp/work"),
                pins: [.init(action: "pin", url: "https://claude.ai/artifact/X")]))
        #expect(!withPins.joined(separator: " ").contains("Artifact(action:pin)"))
        #expect(t.hookCommand(r) == "'/opt/hook' --hook '/tmp/work/runs/r1/pass-1/policy.json'")
    }

    @Test func settingsRunTheHookOnEveryCallAndTurnConnectorsOff() throws {
        let data = SessionPolicy.settings(hookCommand: "'/x' --hook '/p'")
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["disableClaudeAiConnectors"] as? Bool == true)
        let hooks = json["hooks"] as? [String: Any]
        let pre = (hooks?["PreToolUse"] as? [[String: Any]])?.first
        #expect(pre?["matcher"] as? String == "*")
        let command = (pre?["hooks"] as? [[String: Any]])?.first?["command"] as? String
        #expect(command == "'/x' --hook '/p'")
    }

    @Test func environmentDropsParentSessionMarkersAndAddsClaudeToPath() {
        let t = TerminalSession(claude: "/opt/tools/claude", hook: "")
        let env = t.environment(from: [
            "CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli", "HOME": "/h", "PATH": "/x",
        ])
        #expect(env["CLAUDECODE"] == nil && env["CLAUDE_CODE_ENTRYPOINT"] == nil)
        #expect(env["HOME"] == "/h")
        #expect(
            env["PATH"]?.hasPrefix("/opt/tools:") == true && env["PATH"]?.hasSuffix(":/x") == true)
    }

    @Test func findsTheConfiguredClaudeFirst() throws {
        let fake = try script("")
        #expect(TerminalSession.findClaude(home: tempHome(), configured: fake.path) == fake.path)
    }

    @Test func refusesToStartWhenTheHookDoesntAnswer() throws {
        let dir = tempHome()
        let started = dir.appendingPathComponent("started")
        let claude = try script("touch \"\(started.path)\"", named: "claude", in: dir)
        let broken = TerminalSession(claude: claude.path, hook: "'/nonexistent/hook'")
        guard case .failedToStart(let why) = broken.run(request(dir)) else {
            Issue.record("expected the session not to start")
            return
        }
        #expect(why.contains("permission hook"))
        #expect(!FileManager.default.fileExists(atPath: started.path))
        // A hook that allows everything is just as unacceptable.
        let lax = try script(
            #"cat >/dev/null; echo '{"hookSpecificOutput":{"permissionDecision":"allow"}}'"#,
            named: "lax", in: dir)
        let laxSession = TerminalSession(
            claude: claude.path, hook: SessionPolicy.shellQuoted(lax.path))
        #expect(laxSession.run(request(dir)) != .finished)
    }

    @Test func reportsAPassFolderItCannotMake() throws {
        let dir = tempHome()
        let file = dir.appendingPathComponent("a-file")
        try Data().write(to: file)
        var r = request(dir)
        r.runDir = file.appendingPathComponent("pass-1")
        let t = TerminalSession(claude: "/x/claude", hook: try fakeHook(in: dir))
        guard case .failedToStart(let why) = t.run(r) else {
            Issue.record("expected a preparation failure")
            return
        }
        #expect(why.hasPrefix("can't prepare the session"))
        #expect(r.decisions.lastPathComponent == "hook.log")
    }

    @Test func finishesWhenTheSessionWritesTheDoneFile() throws {
        // A stand-in for claude that writes the done file, then keeps running as interactive
        // Claude Code does. The session must notice and stop it.
        let dir = tempHome()
        let r = request(dir)
        let stub = try script(
            "echo done > \"\(r.done.path)\"\nexec sleep 30", named: "quick-claude", in: dir)
        let t = TerminalSession(claude: stub.path, hook: try fakeHook(in: dir))
        #expect(t.run(r) == .finished)
        #expect(FileManager.default.fileExists(atPath: r.policyFile.path))
        #expect(FileManager.default.fileExists(atPath: r.settingsFile.path))
    }

    /// The stand-in's tree (a child ignoring SIGTERM and a grandchild), under script(1)'s own
    /// session and process group, is gone when `run` returns; checked by process ID.
    @Test func stopsAProcessTreeThatKeepsRunning() throws {
        let dir = tempHome()
        let pidFile = dir.appendingPathComponent("pids")
        let stub = try script("echo waiting\n" + stubbornTree(pidFile), named: "stuck", in: dir)
        let t = TerminalSession(claude: stub.path, hook: try fakeHook(in: dir))
        let started = Date()
        let outcome = t.run(request(dir, timeout: 1.5))
        guard case .timedOut(let log) = outcome else {
            Issue.record("expected timeout, got \(outcome)")
            return
        }
        #expect(log.contains("waiting"))
        #expect(Date().timeIntervalSince(started) < 15)
        let tree = pids(in: pidFile, count: 3)
        #expect(tree.count == 3)
        for pid in tree { #expect(!alive(pid), "process \(pid) still running") }
    }

    @Test func reportsAnEarlyExit() throws {
        let dir = tempHome()
        let stub = try script("echo 'not signed in'\nexit 1", named: "claude", in: dir)
        let t = TerminalSession(claude: stub.path, hook: try fakeHook(in: dir))
        guard case .exitedEarly(_, let log) = t.run(request(dir)) else {
            Issue.record("expected an early exit")
            return
        }
        #expect(log.contains("not signed in"))
    }
}
