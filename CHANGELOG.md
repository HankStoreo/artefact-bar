# Changelog

All notable changes to this project are recorded here, in the format of [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The version is `VERSION` in [scripts/build-app.sh](scripts/build-app.sh). The manifest and categories files carry their own schema versions (see [docs/Manifest.md](docs/Manifest.md)); a change to those fields is a schema bump, whatever the app version.

## Unreleased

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
