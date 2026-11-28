# Manifest and config formats

The app reads these files from `~/Library/Application Support/artefact-bar/`: the manifest, `categories.json` and `config.json` (the three you might edit), plus `opens.json`, `pins.json`, `seen.json`, `suggestions.json`, `sync-status.json` and `suggestion-status.json`, which the app and the sync keep for themselves. All are optional; the app says what is missing. Worked examples are in [examples/](../examples).

## `artefacts.json`: the manifest

Written by a sync adapter (or by hand). The app only reads it.

| Field | Type | Meaning |
|---|---|---|
| `schema` | string | `artefact-bar.manifest.v2`. v1 is still read; anything else is refused. |
| `synced_at` | ISO 8601 time | When the list was taken. The app warns when it is older than `stale_after_hours`. |
| `source` | string | Which adapter wrote it, e.g. `claude-code` or `hand`. |
| `artefacts` | array | One object per artefact, below. |
| `order` | string | Optional. `opened` means the array lists your own artefacts most recently opened first, so Recent follows the array. Absent, Recent goes by `updated_on`. |

Each artefact:

| Field | Type | Required | Meaning |
|---|---|---|---|
| `url` | string | yes | `https://` link; the key, so it must be unique. |
| `title` | string | yes | Not blank. |
| `updated_on` | `YYYY-MM-DD` | yes, except when `shared` | The day it was last updated. A day, not a time: Claude Code's listing gives only the date, and gives none for shared artefacts. |
| `pinned` | bool | no (false) | Pinned in claude.ai. Pinned is sorted alphabetically. |
| `kind` | string | no (`web page`) | Free text, e.g. `Doc`, `Slides`. Shown beside the title when not `web page`. |
| `shared` | bool | no (false) | Someone else owns it and shared it with you. |

**v1 to v2.** v2 adds `order` and lets a shared artefact leave out `updated_on`. A v1 file is a valid v2 file apart from its `schema` value.

Writers must replace the file atomically (write a temporary file, then rename), so the app never reads half a file.

## `categories.json`

Schema `artefact-bar.categories.v2` (the app writes it; a v1 file, with no `schema`, still reads; any other schema is refused). Ordered rules, per-URL overrides, hidden URLs, your own names for artefacts, and symbols chosen in the panel. An artefact takes the override if there is one, otherwise the first rule that matches its listed title, otherwise Uncategorised. Pinned artefacts also appear in their category. A hidden artefact shows only under *Hidden* (and in Pinned, if pinned).

A rule has `category`, an optional `symbol`, and either `keywords` (plain words or phrases, any of which in the title matches, ignoring case) or `match` (a case-insensitive regular expression, for hand editing). The panel only ever writes `keywords`.

Artefacts shared with you join a category by override, or by rule when `rules_include_shared` is on (the default). One in a category shows there, with the people symbol, and not in *Shared with me*, which keeps the rest.

With no categories at all, there is no *Uncategorised*: your own artefacts go in a folded *All yours* group, left out when Recent already shows every one of them.

The panel edits this file. Row menu: *Move to category* sets an override (*New category…* makes one with a name you type; *Back to the rules* removes the override), *Hide* or *Unhide* edits `hidden`, *Rename…* sets a name in `renamed`. Heading menu: *Rename…* rewrites the category's rules, overrides and symbol (a name that exists already merges the two, after a confirmation), *Symbol* sets `symbols`, *Delete category* removes its rules, overrides and symbol so its artefacts fall back to other rules or Uncategorised. Before each change the app copies the file to `categories.json.bak`; *Undo* in the footer puts that back. The app rewrites the file with sorted keys, so formatting you added by hand isn't kept.

A renamed artefact shows your name everywhere, and search finds it by either name. Rules still match the listed title, so renaming never moves an artefact to another category. Rows whose shown title repeats another's give the date (`14-Mar-26`) rather than "3d ago", to tell them apart.

```json
{
  "schema": "artefact-bar.categories.v2",
  "rules": [
    { "category": "Build Trackers", "keywords": ["Build Tracker"], "symbol": "hammer" },
    { "category": "Strategy", "match": "Strategy|Roadmap", "symbol": "map" }
  ],
  "overrides": { "https://claude.ai/artifact/…": "Strategy" },
  "hidden": ["https://claude.ai/artifact/…"],
  "renamed": { "https://claude.ai/artifact/…": "Team dashboard" },
  "symbols": { "Strategy": "book" }
}
```

`symbol` is an SF Symbol name; one in `symbols` wins over the rule's. Categories show A to Z by name, with titles A to Z inside each; Uncategorised is last. Rule order decides only which rule matches first.

## `suggestions.json`

Categories Claude suggested, written by the sync and answered in the panel. Schema `artefact-bar.suggestions.v1`; `mode` (`new` for a first set, `sort` for leftovers placed in your categories), `status` (`offered`, `kept` or `dismissed`), `created_at`, and `categories`, each with `name`, `symbol`, `keywords` and `urls` (the artefacts Claude placed there).

A plain sync suggests once, after it succeeds, when the library holds 20 or more artefacts, `categories.json` has no rules or overrides, and there is no `suggestions.json`. `artefact-bar-sync --suggest` asks for a first set; `--sort` asks for the Uncategorised artefacts (and unplaced shared ones, with `rules_include_shared`) to be placed in your categories. Both are in the footer's `…` menu.

The question goes to `claude -p` with nothing to act with: no built-in tools (`--tools ""`), no MCP tools (`--disallowedTools "mcp__*"`, `--strict-mcp-config`, claude.ai connectors off), safe mode (no CLAUDE.md, skills, plugins' customisations or hooks), no settings files (`--setting-sources ""`), no slash commands and no saved session. So the session can only answer. Titles are given as numbered data lines. The answer is checked before anything is written: indices must exist, an artefact is placed once, names are at most 20 characters, unique and not a section's name, symbols come from a fixed set, keywords are short plain text, a keyword that would match an artefact placed in another suggested category is dropped, and in `sort` mode only your existing category names are kept. A reply that fails the check is reported in `suggestion-status.json` and changes nothing.

*Keep* writes the ticked categories (all of them, unless *Edit…* left some out): keywords become rules after any you have, and each artefact Claude placed that the rules don't put there becomes an override. An override you set yourself is never replaced. The suggestion is marked `kept` only after `categories.json` is saved; if marking it fails, the panel says so and *Keep* can be pressed again, which adds no rule twice. *Not now* marks it `dismissed`; the footer's `…` menu can ask again.

## `config.json`

Every field is optional.

| Field | Default | Meaning |
|---|---|---|
| `manifest_path` | `…/artefact-bar/artefacts.json` | Where the manifest is. `~` is expanded. |
| `categories_path` | `…/artefact-bar/categories.json` | Where the category rules are. |
| `stale_after_hours` | 72 | Warn after this long without a sync. 72 covers a weekend when the schedule runs on weekdays. |
| `recent_count` | 10 | Rows in Recent. |
| `older_after_days` | 14 | Inside a category, artefacts neither updated nor opened from the panel for longer than this fold under *Older*. 0 turns it off. Searching shows everything. |
| `rules_include_shared` | true | Category rules also place artefacts shared with you; those leave *Shared with me*. False keeps shared artefacts out of categories unless you move one by hand. |
| `mark_colour` | none | The menu bar cards' colour while the panel is open, as `#RRGGBB`. Unset or unreadable uses the app's own orange. |
| `profile` | `auto` | `author`, `reader` or `auto`. A reader gets *Shared with me* straight after Recent; an author gets the categories first. `auto` decides from `opens.json` once it holds 10 opens (a reader when more than half of the recent ones were shared artefacts), and before that from the manifest (a reader when more artefacts are shared with you than are yours). |
| `sync.claude_path` | found in the usual places | The `claude` executable. |
| `sync.work_dir` | `…/artefact-bar/sync` | Folder the sync session runs in. Claude Code must trust it once. |
| `sync.timeout_seconds` | 420 | Give up after this long. |
| `sync.scope` | `all` | `all` (yours and those shared with you), `mine` or `shared`. |
| `sync.model` | Claude Code's default | Model for the sync session. |

## `opens.json`

Written by the app each time you open an artefact from the panel; kept on this Mac only. `schema` (`artefact-bar.opens.v1`), `last` (URL → time of the last open, kept 90 days) and `recent` (the last 100 opens, newest first, each with `url`, `at` and `shared`). A missing or unreadable file is treated as empty.

It feeds three things the listing can't: Recent (shared artefacts get in only through it, since the listing gives them no order or date), the *Older* fold (an artefact opened recently stays out), and the `auto` profile.

**How Recent merges the two.** Anything opened from the panel since the last sync comes first, newest first. Then your own artefacts in the manifest's order; a shared artefact you opened from the panel goes in before the first of yours that was surely last active earlier, judged by the time you last opened it from the panel, the day it was updated, or the same for anything below it in the list.

## `pins.json`

Pins and unpins asked for from the panel's row menu, waiting for the sync. Schema `artefact-bar.pins.v2`: `revision` (a counter that only goes up) and `requests`, each with `url`, `pin` (true to pin), `requested_at`, `attempts`, `revision` (the counter's value when it was asked for) and `claimed` (a sync may be carrying it out). A v1 file, with no `schema` or revisions, still reads: its requests are numbered in file order.

Each artefact has at most one request: your latest choice. The app shows it at once ("pinning…" in place of the date) and starts a sync. Asking for what the manifest already shows withdraws a request no sync has claimed; a claimed one may already have been carried out, so the new choice replaces it as a newer request instead.

A sync claims every waiting request, asks Claude Code to make exactly those changes before it lists (the permission hook allows no others), then settles exactly the revisions it claimed against the listing: a confirmed request is removed; one not yet done counts an attempt and is dropped after 3, or at once if the artefact is no longer listed. A request made while the sync ran has a newer revision and is left alone; the same job then runs a follow-up pass for it (at most two follow-ups), whether the app or the schedule started the job. A pass that produces no usable listing releases its claims and counts an attempt. The app and the sync edit this file under a lock (`pins.json.lock`); if the lock can't be taken, nothing is read or written and the change is refused with an error. Only plain `https://` URLs go into the prompt; others are dropped.

## `seen.json`

Written by the app each time the panel opens; kept on this Mac only. `library` maps each artefact's URL to its updated date (`""` for a shared artefact, which has none). When the manifest holds an artefact that isn't there, or one whose date has changed, the menu bar mark shows a dot until the panel next opens. A missing file shows no dot.

## `sync-status.json`

Written by the sync adapter after every catalogue sync, under the job lock: `attempted_at`, `ok`, `message`, `scope` (the listing scope of the last good sync, so a scope change isn't mistaken for lost artefacts), and, when the `claude` CLI's version could be read, `claude_version` (this attempt's) and `last_good_claude_version` (the most recent good sync's, carried across failures). A result is never written over a newer one. A job turned away because another is running writes nothing. The app shows a failed attempt that is newer than the manifest. After pins were tried, the message ends with what happened, e.g. "; 1 pin change made". A failure on a different CLI version from the last good sync ends "(Claude Code changed from 2.0.1 to 2.1.0 since the last good sync.)", since a new CLI has broken the sync before; `ArtefactBar --check` prints the version and any change. Files without the version fields still read.

## `suggestion-status.json`

Written by each suggestion job (the automatic one after a sync, `--suggest` and `--sort`): `attempted_at`, `ok`, `message` and `mode`. It is kept apart from `sync-status.json`, so a suggestion can neither hide a failed sync nor count as a good one. The footer shows a failed suggestion until the next sync.

## The Claude Code adapter

`artefact-bar-sync` starts an interactive Claude Code session under a hidden pseudo-terminal (the Artifact tool is not available to `claude -p`), asks it to make any waiting pin changes, then to copy the Artifact tool's listing verbatim into `listing.txt`, then parses that text itself. `artefact-bar-sync --print-prompt` shows exactly what the session is asked. Category suggestions use a separate `claude -p` call with no tools; see `suggestions.json` above.

**Jobs.** One job runs at a time: a lock (`sync.lock` in the sync folder) is held for the whole run, from the listing through the automatic suggestion to writing the statuses, and the explicit suggestion jobs take it too. A job that finds it held does nothing and exits with code 75; the app tries again a minute later, at most three times in a row. Each job works in its own folder, `runs/<time>-<id>/`, with one subfolder per listing pass (`policy.json`, `settings.json`, `session.log`, `hook.log`, `listing.txt`, `listing.done`) and one for a suggestion (`suggest.prompt.txt`, `suggest.reply.txt`, `suggest.stderr.txt`). The newest five are kept.

**Permissions.** The session's tool calls are decided by Claude Code's PreToolUse hook, which runs `artefact-bar-sync --hook <policy.json>` and allows only: ToolSearch; the Artifact tool's `list` in the configured scope, with no parameters but `scope`, `limit` and `page_token`; `pin` or `unpin` for exactly the claimed requests; and Write to exactly that pass's `listing.txt` and `listing.done`. Nothing is pre-allowed on the command line, so the hook is the only approver; a call it can't answer falls back to a permission prompt nobody answers, and the pass times out. Independently of the hook, the command line removes Bash, Edit, NotebookEdit, WebFetch, WebSearch, Agent and every MCP tool, and denies the Artifact tool's publish, delete, read, open and quickstart actions (and pin and unpin when no change is queued). It loads no settings files (`--setting-sources ""`), only the run's own settings (the hook, claude.ai connectors off), no MCP servers and no slash commands. Before starting, the sync runs the hook once with a call it must refuse and once with one it must allow, and doesn't start if either answer is wrong. The folder must still be trusted once by hand.

**Checks on the listing.** The parse refuses: rows outside a page; a page whose rows don't match its header's count; a continuation ("More exist") line anywhere but the end of a page, or a last page that has one; a page after the last page; a page token or artefact seen twice; a header or row of another scope; a link that isn't a claude.ai artefact link; and anything it doesn't recognise. A single page whose header counts zero is a recognised, successful empty listing (the tool's wording for an empty scope hasn't been seen yet; any other wording is refused, which keeps the previous manifest). A refused listing never replaces a good manifest.

**What the checks can't prove.** The listing is copied by the model, so it is evidence of what the tool returned, not proof. A copy that leaves out whole pages *and* their continuation lines is self-consistent and passes. The sync narrows that case: a listing of 20 or more artefacts that shrinks to less than half is held, the previous manifest kept, and is taken only when the next sync lists exactly the same artefacts (a changed `sync.scope` is exempt). A real clear-out is therefore delayed by one sync, never blocked; Refresh runs that sync at once.

**Stopping.** Claude Code and everything it starts are stopped as one: the sync tracks the process tree it launched (including processes in the separate session `script(1)` creates), freezes it, asks it to stop, waits up to 3 seconds, force-stops what is left, and reaps it before reporting. Only processes the job started are touched.
