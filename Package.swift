// swift-tools-version: 6.0
// One package, no third-party dependencies (see docs/Architecture.md §1).
// Swift 6 language mode gives complete strict-concurrency checking; `make type`
// adds -warnings-as-errors, so a warning fails the gate.
import PackageDescription

let package = Package(
    name: "artefact-bar",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ArtefactBarCore", targets: ["ArtefactBarCore"]),
        .executable(name: "artefact-bar-sync", targets: ["artefact-bar-sync"]),
        .executable(name: "ArtefactBar", targets: ["ArtefactBar"]),
    ],
    targets: [
        // Product logic (manifest, categories, ordering, search, pins, opens, suggestions). Imports
        // Foundation only; loads and saves its own JSON files at paths it is given.
        .target(name: "ArtefactBarCore"),
        // Sync adapter (option 1b): runs Claude Code unattended and writes the manifest.
        .target(name: "ArtefactBarSync", dependencies: ["ArtefactBarCore"]),
        .executableTarget(name: "artefact-bar-sync", dependencies: ["ArtefactBarSync"]),
        // The menu bar app: NSStatusItem plus a SwiftUI panel. Reads files only.
        .executableTarget(name: "ArtefactBar", dependencies: ["ArtefactBarCore"]),

        // Repo tooling: commit-message rules and the repo guard. Not shipped in the app.
        .target(name: "RepoTooling"),
        .executableTarget(name: "commit-msg", dependencies: ["RepoTooling"]),
        .executableTarget(name: "repo-guard", dependencies: ["RepoTooling"]),

        .testTarget(name: "ArtefactBarCoreTests", dependencies: ["ArtefactBarCore"]),
        .testTarget(name: "ArtefactBarSyncTests", dependencies: ["ArtefactBarSync"]),
        .testTarget(name: "RepoToolingTests", dependencies: ["RepoTooling"]),
    ],
    swiftLanguageModes: [.v6]
)
