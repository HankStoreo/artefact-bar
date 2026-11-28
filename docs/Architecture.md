# Architecture

## 1. Stack

The stack is small on purpose: the compiler, package manager, test framework, formatter and coverage tool all ship with Apple's Command Line Tools.

| Concern | Choice | Pinned in |
|---|---|---|
| Language | Swift 6, language mode 6 (complete strict-concurrency checking) | `.swift-version` (6.3), `Package.swift` |
| Build | Swift Package Manager, Command Line Tools only (no Xcode) | `Package.swift` (tools 6.0) |
| UI | AppKit `NSStatusItem` plus a SwiftUI panel | — |
| Platform | macOS 14 or later | `Package.swift` |
| Tests | Swift Testing (ships with Command Line Tools) | toolchain |
| Format and lint | `swift format` (ships with the toolchain), strict lint | toolchain, `.swift-format` |
| Type gate | compiler with `-warnings-as-errors` | `scripts/swift-test.sh` |
| Coverage | `llvm-cov` ratchet | `coverage-floor.txt` |
| Hooks | lefthook 2.2.2, gitleaks 8.30.1 | `scripts/setup.sh` (SHA-256 pinned) |
| Third-party Swift packages | none | — |

### Why Swift

This is a native macOS menu bar item, so the choices follow from that:

1. **The UI is native.** A status item with a SwiftUI panel is first-party Swift. From TypeScript it would mean Electron or Tauri (a bundled browser engine, around 100 MB, for one panel); from Python, PyObjC plus a bundled interpreter. Both add a runtime and a packaging step that Swift does not need.
2. **Nothing to install beyond Apple's Command Line Tools.** The compiler, SwiftPM, Swift Testing, `swift format` and `llvm-cov` all ship there. `make setup` only fetches the two hook tools. That keeps setup hermetic and the dependency surface at zero.
3. **One language for the whole repo.** The sync adapter and the repo tooling (commit-message rules, repo guard) are Swift too, so there is one toolchain to pin and no second runtime only for tooling.
4. **No lockfile to keep.** With no third-party packages there is no `Package.resolved`; if one is ever added, it is committed.

### The gates

| Gate | Here |
|---|---|
| Strict types | Swift 6 language mode (data-race safety, complete concurrency checking) and `-warnings-as-errors` over sources and tests (`make type`) |
| No untriaged warnings | `swift format lint --strict` (every finding fails) and compiler warnings as errors; suppressions need a same-line reason |
| Formatter | `swift format`, configured in `.swift-format`, with `.editorconfig` |
| Hooks | lefthook binary pinned by hash; commit-msg rules in Swift (`Sources/RepoTooling/CommitMessage.swift`) |
| Coverage | `llvm-cov` line coverage over `Sources/`, ratchet in `coverage-floor.txt`, run by `make coverage` in `check`; the app executable is excluded (`docs/Testing.md` §4) |
| Complexity limit | None: `swift format` has no complexity rule and no third-party linter is allowed. Review and the 100-column limit are the only checks |
| Accessibility | Partial: a source test fails if a control without a text title lacks an accessibility label (`AppSourceTests`); no automated check per theme. Recorded in `docs/Testing.md` §7. |

## 2. Shape and boundaries

```
Sources/
  ArtefactBarCore/    logic: manifest, listing parser, categories and their edits, sections, search,
                      labels, config, pin queue, open history, seen state, suggestions; loads and
                      saves its own small JSON files at paths it is given
  ArtefactBarSync/    the sync adapter: Job (the lock and run folders), Syncer (passes, checks,
                      atomic write), TerminalSession, SessionPolicy (the permission hook),
                      OwnedProcess (start, track and stop a process tree), Suggester (one
                      tool-less `claude -p` call)
  artefact-bar-sync/  sync entry point (schedule and Refresh run it)
  ArtefactBar/        the app: status item, panel, Theme.swift, --check, --snapshot
  RepoTooling/        commit-message rules and the repo guard (not shipped)
  commit-msg/, repo-guard/
Tests/                one test target per library; app source checks live in ArtefactBarCoreTests
examples/             invented manifest and categories, parsed by the tests
```

Dependency direction: `ArtefactBar` and `ArtefactBarSync` depend on `ArtefactBarCore`; the core imports Foundation only, and a structure test fails if it imports anything else; the app never depends on the sync library, it only runs the `artefact-bar-sync` executable bundled beside it. Nothing depends on `RepoTooling` except its two entry points.

Runtime:

```
launchd (weekdays, 2-hourly) ─┐
panel Refresh / Suggest / Sort┴─> artefact-bar-sync ── job lock held throughout, runs/<run>/ per job
                                        │
                                        ├─> script(1) ─> claude (interactive, Artifact tool)
                                        │        every tool call ─> artefact-bar-sync --hook policy.json
                                        │        └─> runs/<run>/sync/pass-N/listing.txt, listing.done
                                        ├─> Listing.parse(scope) ─> reduction check ─> artefacts.json (atomic)
                                        │        + pins settled by revision, follow-up pass if needed
                                        │        + sync-status.json
                                        └─> Suggester (once) ─> claude -p, no tools ─> suggestions.json
                                                 + suggestion-status.json
ArtefactBar (menu bar) ─> reads config.json, artefacts.json, categories.json, sync-status.json,
                          suggestion-status.json, suggestions.json; writes categories.json,
                          pins.json, opens.json, seen.json
```

## 3. Design choices that shape the code

- **The manifest is the public contract**. The app reads only a local JSON manifest (`schema: artefact-bar.manifest.v2`; v1 files are still read). Any adapter, or a person, can write it.
- **The app holds no claude.ai credential and never calls claude.ai**. A separate sync step fills the manifest.
- **The sync runs unattended**: an interactive Claude Code session under a hidden pseudo-terminal, every 2 hours on weekdays and from the panel's Refresh button. A failed sync leaves the previous manifest in place.
- **Theme values in one file**: every colour, font and spacing value lives in `Theme.swift`, with a test that fails if a style value appears elsewhere.
- **Determinism seams**: the clock is passed in to anything that computes ages or "today"; the sync adapter runs the external process through one injectable seam, so tests use a fake.
- **Typed config**: one `Codable` config file in the user's Application Support folder, with defaults in code. No environment variables. Formats in [Manifest.md](Manifest.md).
- **The sync session only copies text**: parsing and checking happen in `Listing`, which checks each page's header, count and continuation line, repeats and scope, and refuses anything else. A copy that leaves out whole pages with their continuation lines can't be detected from the text; a big shrink is held until a second sync agrees (`Syncer`).
- **Permissions are enforced, not requested**: the listing session's every tool call goes to a PreToolUse hook (`artefact-bar-sync --hook`, `SessionPolicy`) that allows only the list, the claimed pin changes and writes to the pass's two files; the command line denies the dangerous Artifact actions, MCP and the other tools outright. The suggester runs `claude -p` in safe mode with no tools of any kind.
- **One job at a time, each in its own folder**: `Job` holds the sync lock for the whole operation; a busy job exits 75 and writes nothing. Catalogue and suggestion outcomes go to separate status files.
- **Processes are owned and reaped**: `OwnedProcess` starts each child in its own process group, tracks its descendants (and the separate session `script(1)` makes), and stops the whole tree with a bounded TERM-then-KILL before reporting.
- **Shared artefacts**: the sync lists scope `all`; manifest v2 lets a shared artefact leave out `updated_on`. Shared artefacts get their own section unless a category rule matches them (`rules_include_shared`, default on).
- **Recent by last opened**: the sync records the listing's order as `order: opened`; Recent shows 10 rows, merged with shared artefacts opened from the panel (`opens.json`, this Mac only).
- **Older folds away**: inside a category, anything neither updated nor opened from the panel for 14 days (`older_after_days`) sits under a folded *Older* row.
- **Row menu edits the categories file**: move to a category (an override), hide, rename (`renamed`), and from a heading rename, merge, symbol or delete. `categories.json` v2 (`artefact-bar.categories.v2`; v1 still reads); each change saves a backup first so the footer can undo it.
- **Pins go through the sync**: the app queues your latest choice per artefact in `pins.json`, with a revision number; the sync claims, carries out and settles exactly the revisions it tried, and runs a follow-up pass for changes made meanwhile. A change that doesn't take is dropped after 3 syncs. The app still never calls claude.ai.
- **Profile**: `author`, `reader` or `auto` changes section order only.
- **Categories**: rules match `keywords` (plain words) or `match` (a regex, for hand editing); categories sort A to Z; with no categories there is no *Uncategorised*, only a folded *All yours* group.
- **Claude suggests categories once**: after a good sync, with 20 or more artefacts and no categories, one `claude -p` session with no tools gets the titles as data. `Suggestions.parse` checks the answer against closed sets (at most 7 categories; names of 20 characters or fewer, unique and not a section's name; only indices that exist; an unknown symbol becomes a folder) before anything is written to `suggestions.json`; nothing reaches `categories.json` until the user keeps it.
- **The mark shows state**: a menu bar mark drawn in code; a dot when something is new since the panel last opened (`seen.json`); movement drops under Reduce Motion.
- **The core keeps its own file I/O**: each core type loads or saves one small JSON file whole, at a path from `Paths`, so tests use temp folders. The core imports only Foundation.
