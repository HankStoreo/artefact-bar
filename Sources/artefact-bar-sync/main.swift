import ArtefactBarCore
import ArtefactBarSync
import Foundation

// artefact-bar-sync: list your artefacts through Claude Code and write the manifest.
//   artefact-bar-sync                run one sync (the schedule and the Refresh button do this)
//   artefact-bar-sync --print-prompt show what the session is asked to do, and exit
//   artefact-bar-sync --suggest      ask Claude for a first set of categories
//   artefact-bar-sync --sort         ask Claude to place Uncategorised artefacts in your categories
//   artefact-bar-sync --hook <file>  the session's permission hook (Claude Code runs this)
// A plain sync also suggests, once, when the library reaches the threshold with no categories.
// Exit codes: 0 done, 1 failed, 75 another job is running (nothing was done).
let args = CommandLine.arguments

if let i = args.firstIndex(of: "--hook"), i + 1 < args.count {
    let input = FileHandle.standardInput.readDataToEndOfFile()
    let (output, code) = SessionPolicy.hook(
        policyFile: URL(fileURLWithPath: args[i + 1]), input: input)
    if code == 0 {
        print(output)
    } else {
        FileHandle.standardError.write(Data((output + "\n").utf8))
    }
    exit(code)
}

let paths = Paths.user
let config: AppConfig
switch AppConfig.read(from: paths.config) {
case .success(let c): config = c
case .failure(let e):
    FileHandle.standardError.write(Data("artefact-bar-sync: \(e)\n".utf8))
    exit(1)
}

let home = FileManager.default.homeDirectoryForCurrentUser
guard let claude = TerminalSession.findClaude(home: home, configured: config.sync.claudePath) else {
    let status = SyncStatus.record(
        SyncStatus(
            attemptedAt: Date(), ok: false,
            message: "Claude Code not found. Install it, or set sync.claude_path in config.json."),
        claude: nil, at: paths.syncStatus)
    FileHandle.standardError.write(Data("artefact-bar-sync: \(status.message)\n".utf8))
    exit(1)
}

// The hook is this executable, by its absolute path.
let me = Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? args[0]
let syncer = Syncer(
    paths: paths, config: config,
    session: TerminalSession(
        claude: claude, model: config.sync.model, hook: SessionPolicy.shellQuoted(me)),
    claudeVersion: TerminalSession.version(of: claude)
)

if args.contains("--print-prompt") {
    print(syncer.currentPrompt)
    exit(0)
}

let suggester = Suggester(
    paths: paths, config: config, asker: PrintSession(claude: claude, model: config.sync.model))
let job = Job(paths: paths, config: config, syncer: syncer, suggester: suggester)
let kind: Job.Kind =
    args.contains("--suggest")
    ? .suggest(.new) : (args.contains("--sort") ? .suggest(.sort) : .sync)
let outcome = job.run(kind)
print("artefact-bar-sync: \(outcome.message)")
exit(outcome.exitCode)
