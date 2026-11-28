import Foundation

/// One pass of the listing session: what it is asked, where it runs, and what it may do.
public struct SessionRequest: Equatable, Sendable {
    public var prompt: String
    /// The folder Claude Code runs in: the sync folder, which the person has trusted once.
    public var workDir: URL
    /// This pass's own folder: the listing, the done file, the log, the policy and settings.
    public var runDir: URL
    public var timeout: Double
    public var policy: SessionPolicy

    public init(
        prompt: String, workDir: URL, runDir: URL, timeout: Double, policy: SessionPolicy
    ) {
        self.prompt = prompt
        self.workDir = workDir
        self.runDir = runDir
        self.timeout = timeout
        self.policy = policy
    }

    public var listing: URL { runDir.appendingPathComponent("listing.txt") }
    public var done: URL { runDir.appendingPathComponent("listing.done") }
    public var log: URL { runDir.appendingPathComponent("session.log") }
    public var policyFile: URL { runDir.appendingPathComponent("policy.json") }
    public var settingsFile: URL { runDir.appendingPathComponent("settings.json") }
    public var decisions: URL { runDir.appendingPathComponent("hook.log") }
}

/// Runs an interactive Claude Code session under a hidden pseudo-terminal (`script`), because the
/// Artifact tool is not available to `claude -p`. The session is started with the prompt,
/// watched until it writes the done file, then stopped with everything it started. Its terminal
/// output goes to `session.log` in the pass's folder, for diagnosis.
public struct TerminalSession: ClaudeSession {
    public let claude: String
    public let model: String?
    /// The shell command that runs the permission hook, without its policy argument.
    public let hook: String

    public init(claude: String, model: String? = nil, hook: String) {
        self.claude = claude
        self.model = model
        self.hook = hook
    }

    /// The first `claude` found in the usual install locations, or nil.
    public static func findClaude(home: URL, configured: String?) -> String? {
        let candidates =
            [configured].compactMap { $0 } + [
                home.appendingPathComponent(".local/bin/claude").path,
                home.appendingPathComponent(".claude/local/claude").path,
                "/opt/homebrew/bin/claude",
                "/usr/local/bin/claude",
            ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// The CLI's version (`claude --version` prints "2.1.0 (Claude Code)"), or nil if it can't be
    /// read within `timeout` seconds. Recorded with each sync, since a new CLI has broken it before.
    public static func version(of claude: String, timeout: Double = 10) -> String? {
        let dir = FileManager.default.temporaryDirectory
        let out = dir.appendingPathComponent("artefact-bar-version-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: out) }
        guard
            let r = OwnedProcess.run(
                executable: claude, arguments: ["--version"],
                environment: TerminalSession(claude: claude, hook: "").environment(
                    from: ProcessInfo.processInfo.environment),
                directory: dir, stdout: out, timeout: timeout),
            r.wait == .exited(0), let text = try? String(contentsOf: out, encoding: .utf8)
        else { return nil }
        return parseVersion(text)
    }

    /// The first dotted version number in the output.
    static func parseVersion(_ output: String) -> String? {
        output.range(of: #"\d+(\.\d+)+"#, options: .regularExpression).map { String(output[$0]) }
    }

    /// Artifact actions the session can never use, whatever the hook says. Pin and unpin are
    /// added when the job has no pin changes to make.
    static let deniedActions = ["publish", "delete", "read", "open", "quickstart"]

    /// Tools the session can never use: these leave the session's tool list altogether (a bare
    /// name) or are refused whatever is asked (an Artifact action), even if the hook can't run.
    static func disallowedTools(pins: Bool) -> String {
        let actions = deniedActions + (pins ? [] : ["pin", "unpin"])
        return
            (["Bash", "Edit", "NotebookEdit", "WebFetch", "WebSearch", "Agent", "mcp__*"]
            + actions.map { "Artifact(action:\($0))" }).joined(separator: " ")
    }

    /// The command line, without the prompt's content: `script -q <log> claude <prompt> …flags`.
    /// Titles from other people reach the session, so it gets the default permission mode, no MCP
    /// servers and no claude.ai connectors, none of the user's settings files, no skills or slash
    /// commands, and the hook as the only thing that approves a tool call. Nothing is pre-allowed:
    /// if the hook can't run, a write waits for an answer nobody gives and the pass times out.
    public func arguments(_ r: SessionRequest) -> [String] {
        var args = [
            "-q", r.log.path, claude, r.prompt,
            "--permission-mode", "default",
            "--strict-mcp-config",
            "--setting-sources", "",
            "--settings", r.settingsFile.path,
            "--disable-slash-commands",
            "--disallowedTools", Self.disallowedTools(pins: !r.policy.pins.isEmpty),
        ]
        if let model { args += ["--model", model] }
        return args
    }

    /// The hook command for one pass: this hook with the pass's policy file.
    public func hookCommand(_ r: SessionRequest) -> String {
        hook + " --hook " + SessionPolicy.shellQuoted(r.policyFile.path)
    }

    /// The environment for the session: ours, minus the markers a parent Claude Code session sets,
    /// with the `claude` folder on PATH (launchd starts jobs with a minimal PATH).
    public func environment(from base: [String: String]) -> [String: String] {
        var env = base.filter { key, _ in !key.hasPrefix("CLAUDE_CODE_") && key != "CLAUDECODE" }
        let dir = (claude as NSString).deletingLastPathComponent
        env["PATH"] =
            ([dir, "/usr/bin", "/bin", "/usr/sbin", "/sbin"] + [env["PATH"]].compactMap { $0 })
            .joined(separator: ":")
        env["TERM"] = env["TERM"] ?? "xterm-256color"
        return env
    }

    /// Writes the policy and settings, checks the hook answers as the policy says, then runs.
    public func run(_ r: SessionRequest) -> SessionOutcome {
        do {
            try FileManager.default.createDirectory(
                at: r.runDir, withIntermediateDirectories: true)
            try JSONEncoder().encode(r.policy).write(to: r.policyFile, options: .atomic)
            try SessionPolicy.settings(hookCommand: hookCommand(r)).write(
                to: r.settingsFile, options: .atomic)
        } catch {
            return .failedToStart("can't prepare the session: \(error.localizedDescription)")
        }
        if let problem = checkHook(r) { return .failedToStart(problem) }

        let env = environment(from: ProcessInfo.processInfo.environment)
        let process: OwnedProcess
        switch OwnedProcess.spawn(
            executable: "/usr/bin/script", arguments: arguments(r), environment: env,
            directory: r.workDir)
        {
        case .failure(let why): return .failedToStart(why.description)
        case .success(let p): process = p
        }
        let fm = FileManager.default
        let waited = process.wait(timeout: r.timeout, poll: 0.5) {
            fm.fileExists(atPath: r.done.path)
        }
        // Interactive mode doesn't exit by itself; give the last write a moment, then stop it.
        if waited == .condition { Thread.sleep(forTimeInterval: 1) }
        let cleanup = process.stop()
        let tail = String(((try? String(contentsOf: r.log, encoding: .utf8)) ?? "").suffix(4000))
        let note = cleanup.complete ? "" : " (processes left running: \(cleanup.leftover))"
        switch waited {
        case .condition: return .finished
        case .timedOut: return .timedOut(log: tail + note)
        case .exited(let status): return .exitedEarly(status: status, log: tail + note)
        }
    }

    /// Runs the hook as Claude Code will, once with a call it must refuse and once with one it
    /// must allow. Nil when both answers are right; otherwise why the session must not start.
    func checkHook(_ r: SessionRequest) -> String? {
        let probes: [(String, Bool)] = [
            (#"{"tool_name":"Artifact","tool_input":{"action":"publish"}}"#, false),
            (#"{"tool_name":"ToolSearch","tool_input":{"query":"select:Artifact"}}"#, true),
        ]
        for (index, (call, allow)) in probes.enumerated() {
            let input = r.runDir.appendingPathComponent("hook-check-\(index).json")
            let output = r.runDir.appendingPathComponent("hook-check-\(index).out")
            defer {
                try? FileManager.default.removeItem(at: input)
                try? FileManager.default.removeItem(at: output)
            }
            guard (try? Data(call.utf8).write(to: input)) != nil,
                case .success(let p) = OwnedProcess.spawn(
                    executable: "/bin/sh", arguments: ["-c", hookCommand(r)],
                    environment: environment(from: ProcessInfo.processInfo.environment),
                    directory: r.workDir, stdin: input, stdout: output)
            else { return "the sync's permission hook can't be started" }
            let waited = p.wait(timeout: 15, poll: 0.05)
            p.stop(grace: 1)
            let text = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
            let decision =
                allow ? #""permissionDecision":"allow""# : #""permissionDecision":"deny""#
            guard waited == .exited(0), text.contains(decision) else {
                return "the sync's permission hook doesn't answer as it should"
            }
        }
        return nil
    }
}
