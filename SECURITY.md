# Security

## Supported versions

Only the latest release gets fixes. This project is pre-1.0, so update to the newest tag.

## Reporting a vulnerability

Report it privately through this repository's **Security** tab ("Report a vulnerability"). Please don't open a public issue. You should get a reply within a week.

## What to look for

artefact-bar never holds a claude.ai credential and never calls claude.ai itself. The exposure is in the sync (`artefact-bar-sync`), which starts an unattended Claude Code session in your signed-in account to list your artefacts. The likely issues are:

- **Instruction-shaped text reaching the sync session.** Artefact titles, including titles of artefacts other people shared with you, are untrusted. The session's tool calls are decided by a permission hook (`artefact-bar-sync --hook`, `Sources/ArtefactBarSync/SessionPolicy.swift`) that allows only the Artifact tool's `list` in the configured scope, `pin`/`unpin` for exactly the changes queued from the panel, ToolSearch, and Write to the pass's two output files. The command line also denies the other Artifact actions, MCP, Bash, Edit, web tools and sub-agents. A way past either, such as a call the hook allows that it should not, a tool or action that runs without reaching the hook, or a way to make the session publish, delete, pin something not asked for or write anything else, is a vulnerability.
- **Known limit, not a vulnerability report:** a title can still make the model copy the listing wrongly. The parser and the reduction check catch most of that (see "The Claude Code adapter" in `docs/Manifest.md`), but a copy that drops whole pages together with their continuation lines passes once a second sync agrees. Ideas for capturing the listing independently of the model are welcome as issues.
- **The category suggestion session.** It runs `claude -p` in safe mode with no built-in or MCP tools. Anything that gives it a usable tool is a vulnerability.
- **Writes outside the sync folder.** The session may write only its own listing files. A way to make it, or the app, write anywhere else is a vulnerability.
- **Processes outliving a sync,** or a sync stopping processes it didn't start.
- **Anything that makes the app read or send a credential**, or reach the network.
- **Files in `~/Library/Application Support/artefact-bar/`** being read or changed in a way the formats in `docs/Manifest.md` do not allow.
