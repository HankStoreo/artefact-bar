# artefact-bar

A macOS menu bar app that lists your claude.ai artefacts: pinned, recent, shared with you, and grouped by category. Search filters the list; click a row to open it in the browser; Cmd-C copies its link. Right-click a row to pin or unpin it (the next sync makes the change in claude.ai), rename it for yourself, move it to a category or hide it. Claude can suggest categories for you once your library is big enough. Recent includes shared artefacts you opened from the panel, and the panel puts *Shared with me* higher for people who mostly read other people's artefacts. The menu bar mark, a fanned hand of cards, shuffles when you click it, breathes while a sync runs and shows a dot when something is new since you last looked.

![The panel: the mark's shuffle, search, a row menu, suggested categories, light and dark](docs/media/demo.gif)

The demo is rendered offscreen from invented data (`make media`; also [docs/media/demo.mp4](docs/media/demo.mp4)). The row menu in it is a drawn stand-in for the system's.

The app reads a local JSON manifest and holds no claude.ai credentials. A separate sync step, `artefact-bar-sync`, runs Claude Code unattended to list your artefacts and write that manifest. You can also write the manifest by hand or with your own adapter: the format is in [docs/Manifest.md](docs/Manifest.md).

## Quick start

Needs macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`). No Xcode. The sync needs [Claude Code](https://claude.com/claude-code), signed in to a claude.ai account where Claude Code has the **Artifact** tool: that tool is how it lists your artefacts. Check before installing: in a Claude Code session, ask it to list your artefacts. If it can't, the sync can't either, though you can still write the manifest by hand or with your own adapter. After `make install`, Claude Code also has to trust the sync folder once (below).

```sh
make setup     # check the toolchain, fetch the pinned hook tools, install git hooks
make check     # the fast gate: lint, types, tests, coverage, repo guard
make snapshot  # render the panel from invented data to build/snapshot/
make media     # render the demo gif and mp4 to docs/media/ (needs ffmpeg and gifski)
make install   # copy to ~/Applications, start at login, schedule the sync (committed tree only)
make help      # every target
```

`make install` refuses a tree with uncommitted changes, so the installed app always names its commit (`ArtefactBar --check` prints it); `make dev` runs work in progress. After `make install`, Claude Code has to trust the sync folder once: run the `cd … && claude` line it prints, accept, then `/exit`.

The schedule is weekdays, every 2 hours from 08:00 to 20:00. Change `HOURS` and `DAYS` in `scripts/install.sh` and run `make install` again. `make uninstall` removes the app and the schedule and keeps your files.

**What the schedule costs:** every sync is one Claude Code session on your claude.ai account. The default is 7 runs a day on 5 days, 35 sessions a week, plus one when you press Refresh and the one-off category suggestion described under Categories. To spend less, cut `HOURS` (for example `"9 13 17"` is 15 a week) or `DAYS`, then run `make install` again.

## What the sync can do

`artefact-bar-sync` starts a Claude Code session without you watching it, on the schedule above and when you press Refresh, signed in as you. Read this before you install it.

- **Tools it may use:** the Artifact tool (to list your artefacts, and to pin or unpin the ones you asked for in the panel), ToolSearch (which loads the Artifact tool) and Write, limited to the sync folder. It runs with the default permission mode, no MCP servers, none of your own Claude Code settings, and Bash, Edit, web access and sub-agents switched off.
- **What it copies:** the text of the listing, verbatim, into the sync folder. `artefact-bar-sync` checks it and writes the manifest itself; the session does not.
- **Shared titles are untrusted.** With the default scope `all`, titles of artefacts other people shared with you enter the session. The prompt tells it to treat them as data and follow only its numbered steps, but a model can be fooled, and the Artifact tool can publish and update artefacts. If that worries you, set `sync.scope` to `mine` in `config.json` ([docs/Manifest.md](docs/Manifest.md)); *Shared with me* then stays empty.
- **See exactly what it is asked:** `artefact-bar-sync --print-prompt` prints the prompt, including any pin changes waiting, and exits without starting a session. The session's terminal output is kept as `session.log` in the sync folder.

## Keyboard

The search field has focus when the panel opens, so you can do everything without the mouse.

| Key | Does |
|---|---|
| Up, Down | Select the previous or next row |
| Return | Open the selected row in the browser |
| Cmd-C | Copy the selected text if the search field has a selection, otherwise the selected row's link |
| Cmd-K | Menu for the selected row: open, copy, pin or unpin, rename, move to a category, hide |
| Cmd-J | Menu for the panel: fold or open each section and its *Older* fold, the suggestion card, edit a category (rename, symbol, delete), Undo, Refresh, suggest and sort |
| Esc | Close the panel, or leave a rename |

Both menus are ordinary Mac menus: arrows move, a letter jumps, Return chooses, Esc closes.

## Categories

You don't have to set anything up. With a small library the panel is just Pinned, Recent and *Shared with me*. Once you have 20 or more artefacts (yours and shared) and no categories, the sync asks Claude once to suggest a few, from your titles alone, and the panel shows them on a card: *Keep*, *Edit…* or *Not now*. Nothing changes until you keep them.

**What it costs:** the suggestion is one short Claude Code session (about 10 seconds, with no tools), on top of the scheduled syncs. *Sort Uncategorised*, in the footer's `…` menu, is one more each time you use it.

After that, manage categories from the panel. Right-click a row: *Move to category* (with *New category…*). Right-click a category's heading: *Rename…* (renaming to an existing name merges the two), *Symbol* and *Delete category*. *Undo* in the footer puts back the last change to your categories: a move, a hide or unhide, a rename, a heading edit, a delete or *Keep*. Pin and unpin have no undo; pin or unpin again. Category rules use plain keywords; by default they also place artefacts shared with you (`rules_include_shared`). You can still write `categories.json` by hand, with a regular expression if you want one: see [examples/categories.json](examples/categories.json) and [docs/Manifest.md](docs/Manifest.md).

## Repo map

- `Sources/ArtefactBarCore/`: manifest, listing parser, categories, ordering, search, config
- `Sources/ArtefactBarSync/`, `Sources/artefact-bar-sync/`: the Claude Code sync adapter
- `Sources/ArtefactBar/`: the menu bar app (`Theme.swift` holds every style value)
- `Sources/RepoTooling/`, `Sources/commit-msg/`, `Sources/repo-guard/`: repo tooling, not shipped
- `Tests/`: one test target per library
- `examples/`: invented example manifest and categories
- `scripts/`: setup, test wrapper, coverage ratchet, app bundle, install, demo media
- `docs/media/`: the demo gif and mp4, rebuilt by `make media`
- [docs/Architecture.md](docs/Architecture.md), [docs/Testing.md](docs/Testing.md), [docs/Manifest.md](docs/Manifest.md)
- [AGENTS.md](AGENTS.md): instructions for coding agents

## Licence

[MIT](LICENSE).

## Contributions

This repository is a mirror of the maintainer's working repo, refreshed once per release. Issues are welcome; a patch is read, then ported into the working repo by hand, so it may land under a different commit.
