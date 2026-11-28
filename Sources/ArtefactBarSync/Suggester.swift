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

/// Asks with `claude -p` and no tools at all (`--tools ""`): the session can only answer, never act,
/// which is what other people's titles in the prompt call for. The prompt goes in on stdin and the
/// reply comes back on stdout, both through files in the work folder.
public struct PrintSession: ClaudeAsker {
    public let claude: String
    public let model: String?

    public init(claude: String, model: String? = nil) {
        self.claude = claude
        self.model = model
    }

    public func arguments() -> [String] {
        var args = ["-p", "--tools", ""]
        if let model { args += ["--model", model] }
        return args
    }

    public func ask(prompt: String, in dir: URL, timeout: Double) -> Result<String, AskFailure> {
        let input = dir.appendingPathComponent("suggest.prompt.txt")
        let output = dir.appendingPathComponent("suggest.reply.txt")
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(prompt.utf8).write(to: input)
            try Data().write(to: output)
        } catch {
            return .failure(
                AskFailure("Couldn't prepare the suggestion: \(error.localizedDescription)"))
        }
        guard let stdin = FileHandle(forReadingAtPath: input.path),
            let stdout = FileHandle(forWritingAtPath: output.path)
        else { return .failure(AskFailure("Couldn't prepare the suggestion")) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = arguments()
        process.currentDirectoryURL = dir
        process.environment = TerminalSession(claude: claude).environment(
            from: ProcessInfo.processInfo.environment)
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return .failure(AskFailure("Couldn't start Claude Code: \(error.localizedDescription)"))
        }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        if process.isRunning {
            process.terminate()
            return .failure(AskFailure("Claude Code didn't answer within \(Int(timeout)) s"))
        }
        try? stdout.close()
        guard process.terminationStatus == 0,
            let text = try? String(contentsOf: output, encoding: .utf8)
        else {
            return .failure(
                AskFailure("Claude Code ended with status \(process.terminationStatus)"))
        }
        return .success(text)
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
    public func run(_ mode: Suggestions.Mode) -> (ok: Bool, message: String) {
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
            prompt: prompt, in: paths.workDir(config), timeout: config.sync.timeoutSeconds)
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
