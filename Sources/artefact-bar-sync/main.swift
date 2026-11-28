import ArtefactBarCore
import ArtefactBarSync
import Foundation

// artefact-bar-sync: list your artefacts through Claude Code and write the manifest.
//   artefact-bar-sync                run one sync (the schedule and the Refresh button do this)
//   artefact-bar-sync --print-prompt show what the session is asked to do, and exit
//   artefact-bar-sync --suggest      ask Claude for a first set of categories
//   artefact-bar-sync --sort         ask Claude to place Uncategorised artefacts in your categories
// A plain sync also suggests, once, when the library reaches the threshold with no categories.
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
    let status = SyncStatus(
        attemptedAt: Date(), ok: false,
        message: "Claude Code not found. Install it, or set sync.claude_path in config.json."
    ).stamped(claude: nil, previous: SyncStatus.read(from: paths.syncStatus))
    status.write(to: paths.syncStatus)
    FileHandle.standardError.write(Data("artefact-bar-sync: \(status.message)\n".utf8))
    exit(1)
}

let syncer = Syncer(
    paths: paths, config: config,
    session: TerminalSession(claude: claude, model: config.sync.model),
    claudeVersion: TerminalSession.version(of: claude)
)

if CommandLine.arguments.contains("--print-prompt") {
    print(syncer.currentPrompt)
    exit(0)
}

let suggester = Suggester(
    paths: paths, config: config, asker: PrintSession(claude: claude, model: config.sync.model))
let args = CommandLine.arguments
if let mode: Suggestions.Mode =
    args.contains("--suggest") ? .new : (args.contains("--sort") ? .sort : nil)
{
    let (ok, message) = suggester.run(mode)
    SyncStatus(attemptedAt: Date(), ok: ok, message: message)
        .stamped(claude: syncer.claudeVersion, previous: SyncStatus.read(from: paths.syncStatus))
        .write(to: paths.syncStatus)
    print("artefact-bar-sync: \(message)")
    exit(ok ? 0 : 1)
}

var status = syncer.sync()
if status.ok && suggester.isDue {
    let (_, message) = suggester.run(.new)
    status.message += "; " + message
    status.write(to: paths.syncStatus)
}
print("artefact-bar-sync: \(status.message)")
exit(status.ok ? 0 : 1)
