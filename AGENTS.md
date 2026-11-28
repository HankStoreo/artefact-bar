# AGENTS.md

Instructions for coding agents working in this repo.

## Start here

1. [README.md](README.md): what this is, and how to set up.
2. [docs/Architecture.md](docs/Architecture.md): stack, shape, and the design choices that shape the code.
3. [docs/Testing.md](docs/Testing.md): test tiers and gates.
4. [docs/Manifest.md](docs/Manifest.md): the file formats (public contract).

## Verify

`make check` before calling anything done. It is fast and offline. `make help` lists every target.

## Core contracts

Each names the files that change together and the test that fails if it breaks.

1. **The manifest (`artefact-bar.manifest.v2`; v1 is still read) is the public contract.** A change to its fields is a schema version bump, not an edit. Together: `Sources/ArtefactBarCore/Manifest.swift`, `Schema.swift`, `docs/Manifest.md`, `examples/artefacts.json`. Guarded by `ManifestTests` and `ExamplesTests.exampleManifestParses`.
2. **The app never holds a claude.ai credential and never calls claude.ai.** Only a sync adapter talks to Claude Code. Together: `Sources/ArtefactBar/`, `Sources/ArtefactBarCore/`. Guarded by `StructureTests.noNetworkOrKeychainIn`.
3. **Every style value lives in `Theme.swift`.** Together: `Sources/ArtefactBar/Theme.swift` and the view that uses the value. Guarded by `AppSourceTests.styleValuesLiveOnlyInTheme`.
4. **The core imports Foundation only** (it may read and write its own JSON files, at paths it is given). Together: `Sources/ArtefactBarCore/`, `Package.swift`. Guarded by `StructureTests.coreImportsOnlyFoundation`.

## Working rules

- Swift 6, Command Line Tools only. No third-party packages without a recorded decision; `StructureTests.packageDeclaresNoDependencies` fails if `Package.swift` gains one.
- Fixtures are invented: made-up titles, made-up artefact IDs, fixed dates. Never real account data.
- Nothing in the repo names a real person, employer or machine path, apart from the copyright holder in `LICENSE`. `make guard` checks links, `../` paths and home-folder paths, plus a personal deny-list kept in the untracked `local/denylist.txt`.
- Commits: Conventional Commits (`feat:`, `fix:`, `docs:`, …). No AI attribution lines; the commit-msg hook rejects them.
- UK English in docs and user-facing text.

## Where things go

| Change | Where |
|---|---|
| Manifest parsing, categories, ordering, search | `Sources/ArtefactBarCore/` and its tests |
| How the sync runs Claude Code | `Sources/ArtefactBarSync/` and its tests |
| What the sync session may do | `SessionPolicy.swift` (the hook) and `TerminalSession.disallowedTools` together, `docs/Manifest.md` ("The Claude Code adapter"), `SECURITY.md`; prove it with `make test-integration` (`IsolationIntegrationTests`), not only argument tests |
| Panel look and behaviour | `Sources/ArtefactBar/`; style values only in `Theme.swift`; check with `make snapshot` |
| A manifest or categories field | `docs/Manifest.md`, `examples/`, and a schema version bump (contract 1) |
| A config field (`config.json`) | `AppConfig` in `Sources/ArtefactBarCore/Config.swift` (field, init, `CodingKeys`, decoder default), the `config.json` table in `docs/Manifest.md` (config has no schema, since a missing field takes its default), and `ConfigTests` |
| Commit-message rules, repo guard | `Sources/RepoTooling/` and its tests |
| A new make target | `Makefile`, and `docs/Testing.md` if it is a gate |
| A stack or tooling change | `docs/Architecture.md` §1 |
