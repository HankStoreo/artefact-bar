import AppKit
import ArtefactBarCore
import Foundation

// ArtefactBar: the menu bar app.
//   ArtefactBar                  run in the menu bar
//   ArtefactBar --check          print the build and the manifest's state (counts only); exit 0 if fresh
//   ArtefactBar --snapshot <dir> render the panel from invented data to light.png and dark.png
//   ArtefactBar --media <dir>    render the demo video's frames from invented data (make media)

let arguments = CommandLine.arguments

if arguments.contains("--check") {
    let paths = Paths.user
    let config = (try? AppConfig.read(from: paths.config).get()) ?? AppConfig()
    let manifest = Manifest.read(from: paths.manifest(config))
    let freshness = Freshness.of(manifest, now: Date(), staleAfterHours: config.staleAfterHours)
    let info = Bundle.main.infoDictionary ?? [:]
    let version = info["CFBundleShortVersionString"] as? String ?? "dev"
    print("build:      \(version) (\(info["CFBundleVersion"] as? String ?? "not a bundle"))")
    print("manifest:   \(paths.manifest(config).path)")
    switch manifest {
    case .success(let m):
        let pinned = m.artefacts.filter(\.pinned).count
        print("artefacts:  \(m.artefacts.count) (\(pinned) pinned), source \(m.source)")
        print("synced:     \(Labels.age(since: m.syncedAt, now: Date()))")
    case .failure(let e):
        print("artefacts:  none (\(e))")
    }
    switch CategoryConfig.read(from: paths.categories(config)).flatMap(Categoriser.make) {
    case .success(let c): print("categories: \(c.order.count)")
    case .failure(let e): print("categories: \(e)")
    }
    if let s = SyncStatus.read(from: paths.syncStatus) {
        print(
            "last sync:  \(s.ok ? "ok" : "failed"), \(Labels.age(since: s.attemptedAt, now: Date())): \(s.message)"
        )
    }
    if let s = SyncStatus.read(from: paths.syncStatus), let v = s.claudeVersion {
        let change = s.claudeChange.map { ", changed \($0) since the last good sync" } ?? ""
        print("claude:     \(v)\(change)")
    }
    print("state:      \(freshness)")
    exit(freshness == .fresh ? 0 : 1)
}

if let i = arguments.firstIndex(of: "--snapshot") {
    guard i + 1 < arguments.count else {
        print("usage: ArtefactBar --snapshot <dir>")
        exit(2)
    }
    _ = NSApplication.shared
    let ok = MainActor.assumeIsolated {
        Snapshot.render(to: URL(fileURLWithPath: arguments[i + 1]))
    }
    exit(ok ? 0 : 1)
}

if let i = arguments.firstIndex(of: "--media") {
    guard i + 1 < arguments.count else {
        print("usage: ArtefactBar --media <dir>")
        exit(2)
    }
    _ = NSApplication.shared
    let ok = MainActor.assumeIsolated { Media.render(to: URL(fileURLWithPath: arguments[i + 1])) }
    exit(ok ? 0 : 1)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
