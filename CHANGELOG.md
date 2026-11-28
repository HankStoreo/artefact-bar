# Changelog

All notable changes to this project are recorded here, in the format of [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The version is `VERSION` in [scripts/build-app.sh](scripts/build-app.sh). The manifest and categories files carry their own schema versions (see [docs/Manifest.md](docs/Manifest.md)); a change to those fields is a schema bump, whatever the app version.

## Unreleased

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
