# artefact-bar

Artefacts pile up. Finding one again means opening claude.ai and scrolling the gallery, or asking Claude. Pins help only inside the browser, and they cannot group families of related pages.

artefact-bar puts your claude.ai artefacts in the macOS menu bar: pinned, recent and grouped by category, one click from anywhere.

An independent tool. It is not made by, or affiliated with, Anthropic. It lists the Artifacts you make on claude.ai.

<img src="docs/media/demo.gif" width="448" alt="The panel opening from the menu bar, a search for 'build', a right-click menu on a row, a card of suggested categories, then the same panel in dark mode">

The demo is rendered offscreen from invented data (`make media`). The row menu in it is a drawn stand-in for the system's.

## What it does

- Lists your artefacts as Pinned, Recent, Shared with me and by category.
- Filters the list as you type in the search field.
- Opens a row in the browser, or copies its link with Cmd-C.
- Pins and unpins from the panel. The next sync makes the change in claude.ai.
- Lets you rename a row for yourself, move it to a category or hide it.
- Suggests categories once your library is big enough.
- Keeps shared artefacts you opened in Recent, and puts *Shared with me* higher if you mostly read other people's.

The menu bar mark is a fanned hand of cards. When you click it, it highlights, the cards turn orange and shuffle. It breathes while a sync runs. A dot appears when something is new since you last looked.

<img src="docs/media/mark.gif" width="520" alt="The menu bar mark enlarged, light and dark: idle, a click that highlights it and turns the cards orange as they shuffle, the cards breathing during a sync, and a dot for something new">

The app reads a local JSON manifest and holds no claude.ai credentials. A separate sync step, `artefact-bar-sync`, runs Claude Code unattended to list your artefacts and write that manifest. You can also write the manifest by hand or with your own adapter: the format is in [docs/Manifest.md](docs/Manifest.md).

## Quick start

Needs macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`). No Xcode. The sync needs [Claude Code](https://claude.com/claude-code), signed in to a claude.ai account where Claude Code has the **Artifact** tool: that tool is how it lists your artefacts. Check before installing: in a Claude Code session, ask it to list your artefacts. If it can't, the sync can't either, though you can still write the manifest by hand or with your own adapter. After `make install`, Claude Code also has to trust the sync folder once (below).

```sh
make setup     # check the toolchain, fetch the pinned hook tools, install git hooks
make check     # the fast gate: lint, types, tests, coverage, repo guard
make snapshot  # render the panel from invented data to build/snapshot/
make media     # render the README's gifs and still to docs/media/, and mp4s to build/media/ (needs ffmpeg and gifski)
make install   # copy to ~/Applications, start at login, schedule the sync (committed tree only)
make help      # every target
```

`make install` refuses a tree with uncommitted changes, so the installed app always names its commit (`ArtefactBar --check` prints it); `make dev` runs work in progress. After `make install`, Claude Code has to trust the sync folder once: run the `cd … && claude` line it prints, accept, then `/exit`.

The schedule is weekdays, every 2 hours from 08:00 to 20:00. Change `HOURS` and `DAYS` in `scripts/install.sh` and run `make install` again. `make uninstall` removes the app and the schedule and keeps your files.

**What the schedule costs:** every sync is one Claude Code session on your claude.ai account. The default is 7 runs a day on 5 days, 35 sessions a week, plus one when you press Refresh and the one-off category suggestion described under Categories. To spend less, cut `HOURS` (for example `"9 13 17"` is 15 a week) or `DAYS`, then run `make install` again.

## What the sync can do

`artefact-bar-sync` starts a Claude Code session without you watching it, on the schedule above and when you press Refresh, signed in as you. Read this before you install it.

- **What it may do, enforced rather than asked for:** a permission hook (`artefact-bar-sync --hook`) decides every tool call the session makes. It allows the Artifact tool's `list` in your configured scope, `pin` or `unpin` for exactly the changes you asked for in the panel, ToolSearch (which loads the Artifact tool), and Write to exactly two files of its own. It refuses everything else. The command line also refuses the Artifact tool's publish, delete, read, open and quickstart actions, Bash, Edit, web access, sub-agents and every MCP tool, so those stay refused even if the hook can't run. The session gets the default permission mode, no MCP servers or claude.ai connectors, none of your Claude Code settings files, and no skills or slash commands.
- **What it copies:** the text of the listing, verbatim, into a folder of its own for that run. `artefact-bar-sync` checks it strictly and writes the manifest itself; the session does not.
- **Shared titles are untrusted.** With the default scope `all`, titles of artefacts other people shared with you enter the session. A title written to trick the model can at most make it list again, or pin or unpin the artefacts you already asked about; it can't publish, delete or write elsewhere. It could still make the model copy the listing wrongly; the checks below catch most of that, not all ([docs/Manifest.md](docs/Manifest.md), "The Claude Code adapter"). If that worries you, set `sync.scope` to `mine` in `config.json`; *Shared with me* then stays empty.
- **See exactly what it is asked:** `artefact-bar-sync --print-prompt` prints the prompt, including any pin changes waiting, and exits without starting a session. Each run keeps its terminal output (`session.log`) and the hook's decisions (`hook.log`) under `runs/` in the sync folder; the newest five runs are kept.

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

<img src="docs/media/suggestions.png" width="896" alt="The suggested-categories card in the panel, light and dark: five categories with their keywords and counts, a note that nothing changes until Keep, and the buttons Not now, Edit and Keep">

**What it costs:** the suggestion is one short Claude Code session (about 10 seconds, with no tools, MCP servers or customisations), on top of the scheduled syncs. *Sort Uncategorised*, in the footer's `…` menu, is one more each time you use it.

After that, manage categories from the panel. Right-click a row: *Move to category* (with *New category…*). Right-click a category's heading: *Rename…* (renaming to an existing name merges the two), *Symbol* and *Delete category*. *Undo* in the footer puts back the last change to your categories: a move, a hide or unhide, a rename, a heading edit, a delete or *Keep*. Pin and unpin have no undo; pin or unpin again. Category rules use plain keywords; by default they also place artefacts shared with you (`rules_include_shared`). You can still write `categories.json` by hand, with a regular expression if you want one: see [examples/categories.json](examples/categories.json) and [docs/Manifest.md](docs/Manifest.md).

## Repo map

- `Sources/ArtefactBarCore/`: manifest, listing parser, categories, ordering, search, config
- `Sources/ArtefactBarSync/`, `Sources/artefact-bar-sync/`: the Claude Code sync adapter
- `Sources/ArtefactBar/`: the menu bar app (`Theme.swift` holds every style value)
- `Sources/RepoTooling/`, `Sources/commit-msg/`, `Sources/repo-guard/`: repo tooling, not shipped
- `Tests/`: one test target per library
- `examples/`: invented example manifest and categories
- `scripts/`: setup, test wrapper, coverage ratchet, app bundle, install, demo media
- `docs/media/`: the gifs and still the README shows, rebuilt by `make media` (which also writes mp4s to `build/media/`, not committed)
- [docs/Architecture.md](docs/Architecture.md), [docs/Testing.md](docs/Testing.md), [docs/Manifest.md](docs/Manifest.md)
- [AGENTS.md](AGENTS.md): instructions for coding agents

## Licence

[MIT](LICENSE).

## Contributions

This repository is a mirror of the maintainer's working repo, refreshed once per release. Issues are welcome; a patch is read, then ported into the working repo by hand, so it may land under a different commit.
