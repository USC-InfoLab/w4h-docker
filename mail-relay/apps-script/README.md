# W4H mail relay (Google Apps Script)

Pilot installs send mail through this script (ADR-031 §7). It is bound to a Google Sheet in the W4H Gmail account.

**How to set it up, issue tokens, and ship a code change:** follow `w4h-docs/dev/pilot-mail-relay-runbook.md`. That page is written as a walkthrough. This folder is the code clasp uploads; do not paste it into the Apps Script editor.

| File | What it is |
|---|---|
| `Code.gs`, `appsscript.json` | The only files clasp pushes (see `.claspignore`) |
| `.clasp.json.example` | Copy to `.clasp.json` and put the Sheet’s Script ID in it (gitignored) |
| `code.test.mjs` | Runs `Code.gs` against fake Google services; sends nothing |

The optional container with the same contract is the parent `mail-relay/` folder.
