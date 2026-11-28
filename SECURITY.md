# Security

## Supported versions

Only the latest release gets fixes. This project is pre-1.0, so update to the newest tag.

## Reporting a vulnerability

Report it privately through this repository's **Security** tab ("Report a vulnerability"). Please don't open a public issue. You should get a reply within a week.

## What to look for

artefact-bar never holds a claude.ai credential and never calls claude.ai itself. The exposure is in the sync (`artefact-bar-sync`), which starts an unattended Claude Code session in your signed-in account to list your artefacts. The likely issues are:

- **Instruction-shaped text reaching the sync session.** Artefact titles, including titles of artefacts other people shared with you, are untrusted. The session's prompt says to treat listing text as data, and the session runs with a narrow tool list, but a title that gets Claude to publish, pin or write something it should not is a vulnerability.
- **Writes outside the sync folder.** The session may write only its own listing files. A way to make it, or the app, write anywhere else is a vulnerability.
- **Anything that makes the app read or send a credential**, or reach the network.
- **Files in `~/Library/Application Support/artefact-bar/`** being read or changed in a way the formats in `docs/Manifest.md` do not allow.
