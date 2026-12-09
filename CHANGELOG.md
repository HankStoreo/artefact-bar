# Changelog

All notable changes to this project are recorded here, in the format of [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The version is `VERSION` in [scripts/build-app.sh](scripts/build-app.sh). The manifest and categories files carry their own schema versions (see [docs/Manifest.md](docs/Manifest.md)); a change to those fields is a schema bump, whatever the app version.

## Unreleased

## 0.2.1

Fixes the sync for Claude Code 2.1.336 and later. No manifest or categories schema change.

### Fixed

- Every sync failed with "line N not recognised", and the panel kept showing the last good manifest under a warning mark. Claude Code 2.1.336 and later end each listing row with "— you opened <time>", which the strict row check refused. That ending is now accepted and not kept.

## 0.2.0

Reliability and security fixes to the sync. No manifest or categories schema change.

### Security

- The listing session's tool calls are decided by a permission hook (`artefact-bar-sync --hook`), not by the prompt: Artifact `list` in the configured scope, `pin`/`unpin` for exactly the queued changes, ToolSearch, and Write to exactly the pass's two output files. Everything else is refused. The command line also denies the other Artifact actions (publish, delete, read, open, quickstart), every MCP tool, Bash, Edit, web tools and sub-agents, and loads no settings files, skills or claude.ai connectors. The session checks the hook answers correctly before it starts.
- The category suggestion (`claude -p`) now has no MCP tools either. Before, `--tools ""` removed only built-in tools, and MCP servers and claude.ai connectors from your own configuration were still loaded. It also runs in safe mode, with no settings files, hooks, skills or saved session.

### Fixed

- The listing parser checks structure page by page: rows outside a page, a page whose rows don't match its header, a missing or misplaced continuation line, a repeated page or artefact, and a page of the wrong scope are all refused, and the previous manifest is kept. A single `0 … artifacts` page is a recognised empty listing.
- An artefact of yours that is also shared with you, which the tool lists twice (once in each part), keeps its first row; the same row twice is refused.
- A listing of 20 or more artefacts that loses more than half is held once and taken only when the next sync lists exactly the same artefacts (a scope change is exempt), so a copy that dropped whole pages can't replace the library silently.
- Pin and unpin keep your latest choice. Unpinning while a sync was carrying out a pin used to withdraw the unpin and leave the artefact pinned. Requests now carry revision numbers; a sync settles only the revisions it tried, and runs a follow-up pass (at most two) for changes made meanwhile, including during a scheduled sync.
- A pin queue that can't be locked is no longer read and written anyway; the change is refused with an error.
- One job lock now covers the whole run (the listing, the automatic suggestion and the statuses) and the explicit *Suggest* and *Sort* jobs too. A job turned away because another is running writes nothing and exits with code 75; the app tries again a minute later, a bounded number of times. Each run works in its own folder under `runs/`.
- Suggestion results go to `suggestion-status.json`. A suggestion no longer overwrites the sync status, hides a failed sync or counts as a good sync for the Claude Code version history.
- Stopping Claude Code now stops everything it started: the process tree is frozen, asked to stop, given a grace period, force-stopped, and reaped. A timed-out suggestion is cleaned up before it is reported. Early exits are reported apart from timeouts.
- *Keep* on a suggestion marks it kept only after the categories are saved; a partial failure says so and keeping again adds nothing twice. Category edits that can't make their Undo backup change nothing.
- Errors from what you just did stay in the footer across reloads; the "done" notice after a change fades and no longer hides newer problems.
- Section, fold and row identities no longer come from titles, so a category named like a section (Recent, Hidden, …) can't collide with it. New categories can't take a section's name; existing files that use one still work.
- `make install` builds, stages and checks everything (plists are written through `plutil`, so paths with spaces, `&` or `<` are safe) before it stops or replaces the installed app.

### Changed

- `pins.json` is written as `artefact-bar.pins.v2` (a revision counter, and per request `revision` and `claimed`). A v1 file still reads.
- `sync-status.json` gains `scope`. Older files still read.

## 0.1.1

Documentation and media only. No change to behaviour.

### Added

- A README that opens with why the app exists, and a short list of what it does.
- A video of the menu bar mark, enlarged, light and dark: idle, a click, the breathing while a sync runs and the dot for something new (`docs/media/mark.gif`).
- A still of the suggested-categories card, light and dark (`docs/media/suggestions.png`).
- A line saying the app is independent and not affiliated with Anthropic.

### Changed

- The README gifs keep the frames' 2x pixels and show at point size, so they are sharp on a Retina screen. Before, the demo was scaled down and then up again.
- `make media` writes the mp4s, which are for articles, to `build/media/` and no longer commits them. `docs/media/` holds only what the README shows.

## 0.1.0

First public release.

### Added

- A menu bar panel listing your claude.ai artefacts: pinned, recent, shared with you, and by category, with search, open in the browser and copy link.
- Row and heading menus to pin, rename, move, hide and manage categories, with Undo for the last category change.
- Category rules by plain keyword, with optional category suggestions from Claude after a first sync.
- `artefact-bar-sync`, which runs Claude Code unattended to list your artefacts and write the local manifest, on a schedule installed by `make install`.
- An original menu bar mark that shows state: open, syncing, something new.
- The manifest, categories and config formats as a documented contract (`docs/Manifest.md`).
- A demo gif and mp4, rendered offscreen from invented data by `make media`.
- The MIT licence, a security policy, and CI that runs `make check`.
