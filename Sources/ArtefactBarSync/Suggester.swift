import ArtefactBarCore
import Foundation

/// Something that asks Claude one question and returns the reply's text (the seam tests fake).
public protocol ClaudeAsker: Sendable {
    func ask(prompt: String, in dir: URL, timeout: Double) -> Result<String, AskFailure>
}

/// Why asking failed, in words for the status line.
public struct AskFailure: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// Asks with `claude -p` and nothing usable but the answer: no built-in tools (`--tools ""`), no
/// MCP tools (`--disallowedTools "mcp__*"`, `--strict-mcp-config`, claude.ai connectors off), no
/// settings files, hooks, skills, plugins' customisations or CLAUDE.md (`--safe-mode`,
/// `--setting-sources ""`, `--disable-slash-commands`), and no saved session. Other people's
/// titles are in the prompt, so the session can only answer, never act. The prompt goes in on
/// stdin and the reply comes back on stdout, both through files in the job's own folder.
public struct PrintSession: ClaudeAsker {
    public let claude: String
    public let model: String?

    public init(claude: String, model: String? = nil) {
        self.claude = claude
        self.model = model
    }

    /// Settings passed on the command line: connectors and hooks off.
    static let settings = #"{"disableAllHooks":true,"disableClaudeAiConnectors":true}"#

    public func arguments() -> [String] {
        var args = [
            "-p",
            "--safe-mode",
            "--tools", "",
            "--disallowedTools", "mcp__*",
            "--strict-mcp-config",
            "--setting-sources", "",
            "--settings", Self.settings,
            "--disable-slash-commands",
            "--no-session-persistence",
        ]
        if let model { args += ["--model", model] }
        return args
    }

    public func ask(prompt: String, in dir: URL, timeout: Double) -> Result<String, AskFailure> {
        let input = dir.appendingPathComponent("suggest.prompt.txt")
        let output = dir.appendingPathComponent("suggest.reply.txt")
        let errors = dir.appendingPathComponent("suggest.stderr.txt")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(prompt.utf8).write(to: input)
        } catch {
            return .failure(
                AskFailure("Couldn't prepare the suggestion: \(error.localizedDescription)"))
        }
        let process: OwnedProcess
        switch OwnedProcess.spawn(
            executable: claude, arguments: arguments(),
            environment: TerminalSession(claude: claude, hook: "").environment(
                from: ProcessInfo.processInfo.environment),
            directory: dir, stdin: input, stdout: output, stderr: errors)
        {
        case .failure(let why):
            return .failure(AskFailure("Couldn't start Claude Code: \(why.description)"))
        case .success(let p): process = p
        }
        let waited = process.wait(timeout: timeout)
        let cleanup = process.stop(grace: 2)
        let left = cleanup.complete ? "" : " (processes left running: \(cleanup.leftover))"
        switch waited {
        case .timedOut:
            return .failure(AskFailure("Claude Code didn't answer within \(Int(timeout)) s\(left)"))
        case .exited(let status) where status != 0:
            let why =
                ((try? String(contentsOf: errors, encoding: .utf8)) ?? "")
                .split(separator: "\n").last.map { ": " + String($0.prefix(200)) } ?? ""
            return .failure(AskFailure("Claude Code ended with status \(status)\(why)\(left)"))
        case .exited, .condition:
            return .success((try? String(contentsOf: output, encoding: .utf8)) ?? "")
        }
    }
}

/// Suggests categories from the manifest and writes `suggestions.json`. It changes
/// nothing else: the panel asks the person before anything goes into `categories.json`.
public struct Suggester: Sendable {
    public let paths: Paths
    public let config: AppConfig
    public let asker: any ClaudeAsker
    public let now: @Sendable () -> Date

    public init(
        paths: Paths, config: AppConfig, asker: any ClaudeAsker,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.paths = paths
        self.config = config
        self.asker = asker
        self.now = now
    }

    /// The artefacts the question is about: everything for `new`; the Uncategorised ones for `sort`.
    func subject(_ mode: Suggestions.Mode, _ all: [Artefact], _ categories: CategoryConfig)
        -> [Artefact]
    {
        guard mode == .sort else { return all }
        let c = (try? Categoriser.make(categories).get()) ?? .none
        return all.filter { a in
            if c.isHidden(a) || (a.shared && !config.rulesIncludeShared) { return false }
            let placed = c.placement(for: a, includeShared: true) ?? Categoriser.uncategorised
            return placed == Categoriser.uncategorised
        }
    }

    /// Whether the plain sync should go on to suggest: a first suggestion is due.
    public var isDue: Bool {
        guard let m = try? Manifest.read(from: paths.manifest(config)).get(),
            let c = try? CategoryConfig.read(from: paths.categories(config)).get()
        else { return false }
        return Suggestions.isDue(
            artefacts: m.artefacts, config: c,
            existing: Suggestions.read(from: paths.suggestions))
    }

    /// Asks, checks and writes. Returns a short message for the sync status, and whether it worked.
    public func run(_ mode: Suggestions.Mode, in runDir: URL) -> (ok: Bool, message: String) {
        guard let manifest = try? Manifest.read(from: paths.manifest(config)).get() else {
            return (false, "No manifest to suggest categories from")
        }
        let categories: CategoryConfig
        switch CategoryConfig.read(from: paths.categories(config)) {
        case .success(let c): categories = c
        case .failure(let e): return (false, e.description)
        }
        let names = ((try? Categoriser.make(categories).get()) ?? .none).names
        if mode == .sort, names.isEmpty { return (false, "No categories to sort into") }
        let artefacts = subject(mode, manifest.artefacts, categories)
        guard !artefacts.isEmpty else { return (true, "Nothing left to sort") }

        let prompt = Suggestions.prompt(mode: mode, artefacts: artefacts, existing: names)
        let reply: String
        switch asker.ask(
            prompt: prompt, in: runDir, timeout: config.sync.timeoutSeconds)
        {
        case .failure(let why): return (false, why.message)
        case .success(let text): reply = text
        }
        switch Suggestions.parse(
            reply, mode: mode, artefacts: artefacts, existing: names, at: now())
        {
        case .failure(let e): return (false, "Suggestion not usable: \(e)")
        case .success(let s):
            do {
                try s.write(to: paths.suggestions)
            } catch {
                return (false, "Couldn't save the suggestion: \(error.localizedDescription)")
            }
            return mode == .new
                ? (true, "\(s.categories.count) categories suggested")
                : (true, "\(s.placedCount) placed, waiting for you")
        }
    }
}
