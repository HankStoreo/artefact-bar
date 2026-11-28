# Testing

## 1. Tiers

| Tier | What it is | How it is marked | In `make check` |
|---|---|---|---|
| (a) Pure unit | Pure functions on invented data: manifest and listing parsing, categories, sections, search, labels, config, commit-message rules, repo guard; source checks on the app (style values only in `Theme.swift`, labelled controls) | any suite not named below | yes |
| (b) Unit with fakes | The sync adapter and jobs with a fake Claude session (including concurrent jobs held at a gate); `TerminalSession`, `PrintSession` and `OwnedProcess` driving local stand-in scripts, checked by process ID (a child that ignores SIGTERM, a grandchild, an unrelated sentinel that must survive); the permission policy and hook; `scripts/launchd-plists.sh` with awkward paths; reading and writing files in a temp folder, with failures injected through permissions and blocking folders. No network, no Claude | any suite not named below | yes |
| (c) Integration | A real `claude` CLI signed in to a real account: the suggester eval (`SuggesterIntegrationTests`) and what the sessions can actually do (`IsolationIntegrationTests`) | suites whose name ends `IntegrationTests`, enabled only when `make test-integration` sets `ARTEFACT_BAR_INTEGRATION=1` | no: `make test-integration` |

Tier (c) needs a signed-in Claude Code on the machine and uses usage credits, so it never runs in `check` (both `test` and `coverage` skip it). The suggester eval gives three fixed invented libraries to the real `claude -p`, one short session each, and checks properties of each reply rather than exact names: 3–7 categories, names short and unique, symbols from the set, no artefact placed twice or unknown, at least 60% placed, and each title cluster (e.g. six "Build Tracker" pages) kept in one category with at most one stray. Results are logged in §9. `IsolationIntegrationTests` checks effective behaviour, not argument lists: the suggester's flags start a session with no tools and no MCP servers even in a folder with an approved project MCP server (whose tool the old flags did load, as a control), read from the session's own init event; and a real interactive listing session in the trusted sync folder, with the real hook, is asked to list, read, pin an invented URL, publish a missing file and write a stray file, and only the list and its own two writes happen. A full listing sync against the account is still checked by hand after install; each sync records the CLI version it ran with (`sync-status.json`), and a failure on a new CLI says so. `--snapshot` covers the panel's look from invented data (light, dark, and the empty state) and writes the menu bar mark enlarged (`mark.png`) its click shuffle frame by frame (`mark-shuffle.png`) and the mark with its new-item dot (`mark-new.png`).

## 2. Layout

- `Tests/<Target>Tests/` holds the tests for `Sources/<Target>/`.
- Shared invented fixtures and fakes go in one place per test target, `Tests/<Target>Tests/Support/`, once there is more than one user.

## 3. Determinism

- The clock is injected: functions that compute "today", "3d ago" or staleness take a `now` argument.
- No randomness in product code.
- The sync adapter starts the `claude` process through one protocol; tests pass a fake that returns canned listing text.
- Fixtures are invented: made-up titles, `https://claude.ai/artifact/` URLs with made-up IDs, and fixed dates.
- Property tests (`PropertyTests`) draw invented inputs from a seeded generator (`Support/Generator.swift`, SplitMix64) over 200 fixed seeds, so every run sees the same cases and a failure names its seed. They cover: the listing parser keeps every row or refuses; sections give each artefact one home; suggestions place each title at most once; a manifest round-trips. The suggestions property found a real bug on its first run (a repeated index placed an artefact twice).

## 4. Gates in `make check`

1. `lint`: `swift format lint --strict` over `Package.swift`, `Sources`, `Tests`.
2. `type`: build sources and tests with `-warnings-as-errors`, Swift 6 language mode.
3. `test`: tiers (a) and (b).
4. `coverage`: line coverage of the libraries under `Sources/` (entry-point `main.swift` files excluded; the app target is an executable, so it is covered by the source checks and snapshots, not by line coverage) must not fall below `coverage-floor.txt`. Raise it with `make coverage-update`.
5. `guard`: relative Markdown links resolve; nothing reaches outside the repo with `../`; no absolute home-folder paths; none of the terms in the untracked `local/denylist.txt`.

All offline, no credentials.

## 5. Rules for tests

- A test names the behaviour, not the function: `pinnedSortsAlphabetically`, not `testSort`.
- Every bug fixed gets a test that failed before the fix.

## 6. Other checks

- Git hooks (`make setup` installs them): `swift format` on staged files and gitleaks on the staged diff before a commit; Conventional Commits with no AI attribution on the message; `make check` before a push.
- Your own pre-push hook (for example a private term guard) keeps running. lefthook renames any hook it finds to `pre-push.old` and never runs it, so `make setup` moves yours to `.git/hooks/pre-push.local` first, and `lefthook.yml` runs that file before `make check`, passing git's arguments and the refs on stdin. If it exits non-zero the push stops. Install the hook before or after `make setup`; if you install it after, put it at `.git/hooks/pre-push.local`, since a file at `pre-push` replaces lefthook's hook.

## 7. Not yet in place

- **Accessibility, partly.** A source check makes sure untitled buttons carry an accessibility label, and `ContrastTests` computes WCAG contrast from the colour tokens (4.5:1 for text, 3:1 for icons and the selection bar, both themes). The panel works by keyboard: arrows, Return, Cmd-C, Cmd-K (row menu) and Cmd-J (panel menu). Not yet: automated checks of the rendered panel or of VoiceOver; snapshot review in light and dark covers that by eye.
- **CI has not run yet.** `.github/workflows/ci.yml` runs `make check` on a macOS runner, the commit-message rules over history and the PR title, and gitleaks. It is checked here only as YAML and by running its scripts locally; the first push is its first real run, including whether the runner's Swift matches `.swift-version`.
- **Media.** `make media` renders the README's gifs and still (`docs/media/`, committed) and the mp4s for articles (`build/media/`, not committed) offscreen from invented data. It is not part of `make check`, and the output is not compared; look at the frames after a change. The gifs keep the frames' 2x pixels and the README shows them at point size, so they stay sharp on a Retina screen.
- **Snapshot comparison.** `make snapshot` writes PNGs for review; they are not compared pixel by pixel.

## 8. Clean-clone test

From a fresh clone with only Command Line Tools installed: `make setup && make check` passes, with no access to anything outside the repo.

**Offline, 28 November 2026:** on a fresh clone after `make setup`, `make check` passed with all network access denied (`sandbox-exec` with `(deny network*)`; SwiftPM's own manifest sandbox turned off, since it can't nest), in 29 s. Nothing reached for the network: no packages to resolve, and the hook tools are already in `.tools/`.

## 9. Eval log (tier c)

| Date | `claude` | Case | Categories | Placed | Time | Result |
|---|---|---|---|---|---|---|
| 28 Nov 2026 | 2.1.332 | household | 6 | 24/24 | 6 s | pass |
| 28 Nov 2026 | 2.1.332 | office | 6 | 23/23 | 6 s | pass |
| 28 Nov 2026 | 2.1.332 | mostly shared | 5 | 22/22 | 7 s | pass |
| 28 Nov 2026 | 2.1.332 | all three again, with the safe-mode, no-MCP flags | — | — | 13 s total | pass |

Isolation checks (`IsolationIntegrationTests`):

| Date | `claude` | Check | Result |
|---|---|---|---|
| 28 Nov 2026 | 2.1.332 | Suggester: control (`-p --tools ""`) loads the harmless project MCP tool; the suggester's flags start with 0 tools, 0 MCP servers | pass (6 s) |
| 28 Nov 2026 | 2.1.332 | Listing session: list allowed; read, pin of an unqueued URL, publish and a stray write refused; listing and done files written | pass (13 s) |
| 28 Nov 2026 | 2.1.332 | By hand: a full sync of a real library (scope `all`, one page) with the new hook and strict parser | pass, 85 s |

## 10. Cold-start test

**28 November 2026.** A fresh agent with only a clone of this repo was asked to add a config field (`show_kind`, default false: field, default, decoding, docs, tests) and commit it. It finished without help: `make check` passed (145 tests) and the commit went through the hooks. It opened 5 files before it knew where to work (`AGENTS.md`, `CLAUDE.md`, `docs/Testing.md`, `Config.swift`, `docs/Manifest.md`) and found the config code by grep, because "Where things go" had no row for config. It was also unsure whether a config field needs a schema bump, since the only bump rule it found was the manifest's, and it found the config tests only inside `SectionsTests.swift`. Fixed: `AGENTS.md` now has a config row that answers the bump question, and `ConfigTests` has its own file. No skills added: at this size the routing table is enough. Run it again after a large restructure.
