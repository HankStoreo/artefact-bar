import Foundation

/// Runs an interactive Claude Code session under a hidden pseudo-terminal (`script`), because the
/// Artifact tool is not available to `claude -p`. The session is started with the
/// prompt, watched until it writes the done file, then stopped. Its terminal output goes to
/// `session.log` in the work folder, for diagnosis.
public struct TerminalSession: ClaudeSession {
    public let claude: String
    public let model: String?

    public init(claude: String, model: String? = nil) {
        self.claude = claude
        self.model = model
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
        let process = Process()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = ["--version"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning {
            process.terminate()
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return parseVersion(String(decoding: data, as: UTF8.self))
    }

    /// The first dotted version number in the output.
    static func parseVersion(_ output: String) -> String? {
        output.range(of: #"\d+(\.\d+)+"#, options: .regularExpression).map { String(output[$0]) }
    }

    /// The tools the session may use without asking: the Artifact tool (list, and pin or unpin),
    /// ToolSearch (which loads the Artifact tool), and file writes only inside the sync folder. Claude Code applies a path rule to the Write
    /// tool only when it is spelled `Edit(path)`; `Write(path)` is ignored and the session then
    /// waits for an answer nobody gives.
    static func allowedTools(workDir: URL) -> String {
        "Artifact ToolSearch Edit(/\(workDir.path)/**)"
    }

    /// Tools the session can never use, whatever the user's own settings allow.
    static let disallowedTools = "Bash Edit NotebookEdit WebFetch WebSearch Agent"

    /// The command line, without the prompt's content: `script -q <log> claude <prompt> …flags`.
    /// The flags narrow the session: titles from other people reach it, so it gets the default
    /// permission mode, no MCP servers, none of the user's own settings, and a short tool list.
    public func arguments(prompt: String, log: URL, workDir: URL) -> [String] {
        var args = [
            "-q", log.path, claude, prompt,
            "--permission-mode", "default",
            "--strict-mcp-config",
            "--setting-sources", "project",
            "--allowedTools", Self.allowedTools(workDir: workDir),
            "--disallowedTools", Self.disallowedTools,
        ]
        if let model { args += ["--model", model] }
        return args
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

    public func run(prompt: String, in dir: URL, done: URL, timeout: Double) -> SessionOutcome {
        let log = dir.appendingPathComponent("session.log")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        process.arguments = arguments(prompt: prompt, log: log, workDir: dir)
        process.currentDirectoryURL = dir
        process.environment = environment(from: ProcessInfo.processInfo.environment)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return .failedToStart(error.localizedDescription)
        }

        let deadline = Date().addingTimeInterval(timeout)
        var finished = false
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: done.path) {
                finished = true
                break
            }
            if !process.isRunning { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        // Interactive mode doesn't exit by itself; give the last write a moment, then stop it.
        Thread.sleep(forTimeInterval: finished ? 1 : 0)
        stop(process)

        if finished { return .finished }
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return .timedOut(log: String(text.suffix(4000)))
    }

    /// Stops `script` and the `claude` it started: children first, then the parent.
    func stop(_ process: Process) {
        let pid = process.processIdentifier
        let pgrep = Process()
        pgrep.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pgrep.arguments = ["-TERM", "-P", "\(pid)"]
        try? pgrep.run()
        pgrep.waitUntilExit()
        if process.isRunning { process.terminate() }
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        if process.isRunning { kill(pid, SIGKILL) }
    }
}
