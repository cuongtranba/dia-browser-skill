---
name: dia-browser
version: 0.3.0
description: Drives the user's own running Dia browser (with all their logged-in accounts) through agent-browser over CDP instead of launching a fresh Chrome. Use whenever a browser task needs the user's existing sessions — Gmail, GitHub, Cloudflare, dashboards, anything they are already signed in to — or the user mentions Dia, "my browser", "my tabs", "đang login sẵn", or complains that agent-browser keeps opening Chrome and asking them to log in again. Also use when a task needs a specific Dia profile (another account, "profile cuong-dev", "dùng profile khác") — scripts/dia-profile.mjs gives that profile its own headless agent-browser session with the profile's live cookies, without touching Dia's windows. Also use to diagnose "Operation timed out", "connection refused" on port 9222, a stuck "Allow debugging connection?" dialog, or to install/uninstall the DiaAutoAllow helper. Load the agent-browser skill for the command reference; this skill covers only connecting to Dia.
---

# dia-browser

Version 0.3.0. Source and bug reports: https://github.com/cuongtranba/dia-browser-skill (issues welcome;
`scripts/doctor.sh` prints the installed version first, so include it).

agent-browser drives the user's real Dia browser over the Chrome DevTools Protocol. Every
logged-in account in Dia is available, so never ask the user to log in again and never launch
a separate Chrome for these tasks.

For the commands themselves (snapshot, click, fill, wait…) run `agent-browser skills get core`.

## How the connection works

| Link | State when healthy |
| --- | --- |
| Dia remote debugging | On at `chrome://inspect/#remote-debugging`; Dia listens on `127.0.0.1:9222` |
| agent-browser default | `~/.agent-browser/config.json` has `"cdp": "9222"`, so no flag is needed |
| Consent dialog | Dia asks "Allow debugging connection?" for every **new** CDP connection; DiaAutoAllow (pm2 process `dia-auto-allow`, or `DiaAutoAllow.app`) clicks Allow within about a second |
| Accessibility | The process that runs DiaAutoAllow needs it. Under pm2 that is the **pm2 daemon's `node` binary** (the parent of the `osascript` pm2 lists as `script path`), not osascript itself; for the app runner it is `DiaAutoAllow.app`. The watcher reports whether it works in `~/Library/Application Support/dia-browser-skill/watcher.status`, which `doctor.sh` reads |

## Before the first command

Run `scripts/doctor.sh` (in this skill's folder). It checks every link above, including that
DiaAutoAllow can really read Dia's windows through Accessibility and that a real CDP connection
completes within 10 s, and prints a fix for each broken one. The CDP check opens one throwaway
connection, so Dia shows the consent sheet for about a second. It also warns when the screen is
locked or the display is asleep (see Troubleshooting). If the helper was never installed, run
`scripts/install.sh`.

Run agent-browser through `scripts/ab`, which takes the same arguments and kills the command
after 60 s (`DIA_AB_TIMEOUT` changes it). macOS has no `timeout` command, so
`timeout 60 agent-browser …` fails with "command not found".

```bash
AB=~/.agents/skills/dia-browser/scripts/ab
$AB tab new --label work https://github.com   # your own tab, addressable by its label
$AB snapshot -i
$AB tab close work                            # closes that tab and nothing else
```

## Rules

- **Do not close the browser.** `agent-browser close` on a CDP session only detaches the
  agent-browser daemon; never run anything that quits Dia or closes tabs you did not open.
- **Open your own tab, with a label, and close it by that label.** Use
  `tab new --label <name> <url>` for work and `tab close <name>` when done. `tab new` prints
  only the URL, not the tab's id, and `tab close` with no argument closes whatever tab is
  current, which can be the user's. The label is the handle that cannot hit the wrong tab
  (`tab list --json` also gives CDP target ids, which `tab close` accepts). The user is
  browsing in the same window; acting on their active tab can clobber what they are doing. A
  new tab always lands in Dia's default profile; for another profile use
  `scripts/dia-profile.mjs` (below).
- **Never drive Dia's menus or switch a window's profile.** The user browses in Dia while you
  work, so the front window can change under you, and switching a window's profile also
  restores that profile's tabs into it. Profile work goes through `dia-profile.mjs`, which
  only reads cookies from Dia.
- **Always bound agent-browser commands with a timeout, and never retry in a loop.** Against Dia
  a command can block forever with no output and no error (see Troubleshooting). Run it through
  `scripts/ab` (exit 124 means it was killed at the limit); `dia-profile.mjs ab` applies the
  same limit. If one hangs, do not run it again: run Troubleshooting's hang fix first. Each
  retry leaves another stuck client behind.
- **Reuse the default session.** Every new `--session <name>` opens a new CDP connection and
  triggers one consent dialog. DiaAutoAllow handles it, but reusing the default session is
  faster.
- **Treat it as the user's real accounts.** Sending mail, posting, paying, deleting or
  changing settings acts as the user. Confirm before any outward-facing or irreversible action,
  and for more than one item follow the recipe below.
- **Look at Dia, not the screen.** When you need a picture, `scripts/dia-screen.sh shot`
  captures Dia's front window only (`screencapture -l`) and refuses while the screen is
  locked. A full-screen capture can include the user's other apps.

## Irreversible actions in bulk

Deleting repositories, sending messages, closing accounts: one wrong target cannot be undone.

1. **Resolve the exact list first.** Turn the request into concrete targets (full names or
   URLs), show the user that list, and get explicit confirmation of that list. Confirming the
   intent ("delete the old repos") is not confirming the targets.
2. **Do one item end to end, then verify it through an independent channel** before the rest:
   an API or CLI rather than the page that just said "done" (for a deleted GitHub repository,
   `gh api repos/OWNER/NAME` returning 404).
3. **In the batch, check each page before acting:** the heading or name on the page must match
   the expected target exactly. Verify each result the same independent way, and stop at the
   first mismatch or failure instead of continuing.
4. **Work in your own labelled tab and close only it** (`tab close <label>`), then report each
   target with its verified result.

## Other Dia profiles

`scripts/dia-profile.mjs` runs a profile in its own agent-browser session, `dia-<profile>`,
headless by default. It reads that profile's cookies from the running Dia over CDP (read-only,
already decrypted, never written to disk) and sets them into the session, so the session is
logged in as that profile while Dia's windows stay untouched. Sessions of different profiles
run side by side.

```bash
P=~/.agents/skills/dia-browser/scripts/dia-profile.mjs
$P list                                   # profiles, loaded in Dia or not, running sessions
$P open cuong-dev https://github.com      # start or refresh the session (add --headed to watch)
$P ab cuong-dev snapshot -i               # any agent-browser command, against that session
$P ab cuong-dev click @e3
$P close cuong-dev                        # stop the session when done
```

- **Always go through `ab`.** It adds `--config` (an empty config) and `--session dia-<profile>`.
  A plain `agent-browser --session dia-<profile> …` picks up the user config's `"cdp": "9222"`
  and re-attaches that session to Dia.
- **The profile must be loaded in Dia.** CDP only sees profiles that have an open Dia window.
  If `open` reports the profile is not loaded, ask the user to open a Dia window with it
  (File → New Window, then Window → Space 1 → the profile); do not do it yourself.
- **Names:** use the profile's name from `list`, or `Default` for the main profile. Dia profiles
  that share the main profile's data (for example "AI" and "Space 1") are `Default` here.
- **Cookies only, and a snapshot.** Logins kept in localStorage do not carry over, and logins
  made in Dia later need `open` again (it refreshes cookies and keeps the session's pages).

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `Operation timed out` on the first command | Consent dialog waiting and DiaAutoAllow not running or lacking Accessibility | Run `scripts/doctor.sh`; check `pm2 logs dia-auto-allow` (all lines are in the error log, prefixed `info:`/`warn:`/`error:`); grant Accessibility to the process doctor names (under pm2 the pm2 daemon's `node`, or `DiaAutoAllow.app`) in System Settings → Privacy & Security → Accessibility |
| A command hangs: no output, no error, never returns | Often a wedged agent-browser daemon left by an earlier hung or killed command: every new client talks to that daemon, so it hangs whatever Dia does, and the daemon can ignore SIGTERM | Stop retrying. `pkill -9 -f agent-browser` (plain `kill` is not enough; this also stops the user's other agent-browser sessions, so say so), then run `scripts/doctor.sh` and retry **once**, with a timeout. Doctor's own CDP check bypasses the agent-browser daemon: if it passes while agent-browser hangs, the daemon is the culprit; if it fails, follow its fix text |
| Connection refused on 9222 | Dia was restarted and remote debugging is off | Ask the user to re-enable it at `chrome://inspect/#remote-debugging` |
| agent-browser opens a new Chrome | `cdp` missing from `~/.agent-browser/config.json` | `scripts/install.sh`, or pass `--cdp 9222` |
| `Dia has not loaded profile "…"` | No Dia window uses that profile | Ask the user to open one (File → New Window, then switch it to the profile) |
| A profile session shows Dia's tabs | It was called without `ab`, so it re-attached to Dia | `dia-profile.mjs close <profile>`, then `open` again and use `ab` only |
| A site in a profile session asks to log in | That site keeps its login in localStorage, or the login is newer than the session | Run `open` again; if it still asks, do that task in Dia itself |
| `timeout: command not found` (exit 127) | macOS ships no `timeout` | Use `scripts/ab <agent-browser args>`; with coreutils installed, `gtimeout -s KILL 60 agent-browser …` also works |
| A screenshot shows the lock screen, or Dia's windows read as empty through Accessibility | The screen is locked or the display is asleep (`scripts/dia-screen.sh state`, also checked by doctor) | Ask the user to unlock or wake it. CDP commands keep working, so carry on without pictures |
| Need the tabs of a named Dia tab group | Dia keeps group names in its encrypted `tabs.db`; CDP, `chrome.tabGroups` and the Accessibility tree (group rows are unnamed) do not expose them | Ask the user which tabs (or URLs) the group holds; do not guess from sidebar positions |
| Needs a clean, logged-out browser (QA) | The Dia default is wrong for this task | Bypass the user config: `echo '{}' > /tmp/ab-clean.json` then `agent-browser --config /tmp/ab-clean.json --session qa …` |

## Why not Claude in Chrome

`claude --chrome` registers its native messaging host for Google Chrome only, and Dia does not
pick up a host copied into its own `NativeMessagingHosts` folder, so Claude Code cannot reach
the Claude extension inside Dia. CDP through agent-browser is the path that works.
