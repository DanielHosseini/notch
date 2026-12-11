# Tech

## Stack

- Swift 6 toolchain, Swift language mode 5 (`swift-tools-version:5.9`), SwiftPM executable target. macOS 14+.
- SwiftUI for all views, AppKit for the window (`NSPanel`), menu bar (`NSStatusItem`) and app lifecycle.
- Network.framework (`NWListener`) for a tiny loopback HTTP server.
- No third-party packages.

## How data gets in

```
Claude Code ──HTTP hooks──▶ 127.0.0.1:47474/event   (session events, requests)
statusline   ──curl POST──▶ 127.0.0.1:47474/status  (context %, rate limits)
~/.claude/projects/**/*.jsonl ◀── read on demand     (token history)
```

### Hooks (`/event`)

`install.sh` adds HTTP hooks to `~/.claude/settings.json`:

```json
{ "type": "http", "url": "http://127.0.0.1:47474/event", "timeout": 3,
  "headers": { "X-Term": "$HC_TERMINAL_ID", "X-Prog": "$TERM_PROGRAM" },
  "allowedEnvVars": ["HC_TERMINAL_ID", "TERM_PROGRAM"] }
```

HTTP hooks POST the hook's JSON with no process spawned per event. If the app isn't listening, the hook fails as a non-blocking error and Claude Code carries on.

Two kinds of entry:

- **Fast** (`/event`, timeout 3 s): every event. The app answers immediately, so a hung app can delay a tool call by at most 3 s.
- **Hold** (`/event?hold=1`, timeout 600 s): `PermissionRequest`. Only it may be kept open until the user clicks. `AskUserQuestion` is not held: it arrives on the fast `PreToolUse` entry, marks the row waiting (with the question text) and pings, and is answered at once so the terminal shows the question straight away. Its `PostToolUse` sets the row back to working.

| Event | Matcher | What the app does |
|---|---|---|
| `SessionStart` / `SessionEnd` | `*` | Create / remove the session. SessionEnd also releases any held requests. |
| `UserPromptSubmit` | | Task = prompt, phase = working, activity = "Thinking…". |
| `PreToolUse` | `*` (fast) | Activity line ("Editing x.swift"). `AskUserQuestion` marks the row waiting; the question itself stays in the terminal. |
| `PostToolUse(Failure)` | `*` | Back to "Thinking…". Returns early when nothing changed (hot path). |
| `PermissionRequest` | `*` (hold) | Approval card (`ExitPlanMode` shows the plan). |
| `Stop` | `*` | Phase = done, unseen mark, sound. |
| `SubagentStart/Stop` | `*` | Subagent count. |

Held connections are answered by a click:

- Permission allow: `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow","updatedInput":<tool_input>}}}`. `ExitPlanMode` ignores an allow without `updatedInput`, so it is always sent.
- Permission deny: same shape with `"behavior":"deny","message":"…"`.
- "In terminal" / hidden notch / unknown: empty 200 body, meaning no decision, so Claude Code shows its own prompt.

If the hook side hangs up first (timeout, answered in the terminal, session killed), the server notices the closed connection and drops the card. The row stays "waiting" until the next event, because the terminal is now the one asking. Only an answer from the notch flips it back to working. Claude Code doesn't always hang up when you answer in the terminal, so a card is also dropped when its tool then runs (a `PostToolUse` with the same tool and input) or the turn moves on (`Stop`, `UserPromptSubmit`). An `AskUserQuestion` PermissionRequest gets no card at all: it is answered at once, and the question stays in the terminal.

`Notification` is not hooked: `idle_prompt` fires a minute after every turn and would mark idle sessions as "needs you".

### Sessions the app didn't see start

Sessions live in memory and are saved (at most every 2 s) to `~/Library/Application Support/Notch/sessions.json` (mode 600, it contains prompts). On launch they are restored as idle; their next hook event sets the real state. A statusline payload for an unknown `session_id` also creates the session (idle), so anything running before the app started appears as soon as its statusline refreshes, but only if its transcript changed in the last 10 minutes: after a restart every idle session in every pane refreshes too. Sessions known without a hook (discovered or restored) are filled in from disk by `Support/ClaudeProcess.swift`: `~/.claude/sessions/<pid>.json` maps the session to its process, the process environment (`KERN_PROCARGS2`) gives `HC_TERMINAL_ID`/`TERM_PROGRAM` for click-to-focus, and the transcript's last `ai-title` record becomes the task. `prune()` drops sessions whose process is gone (closing a pane sends no SessionEnd) and anything silent for 12 h. It runs every minute and whenever the panel opens; clicking a row whose process is gone removes it instead of focusing nothing. Test copies (`NOTCH_PORT`) never sweep, since their sessions are fake. Rows sort waiting, working, then finished. "Clear N done" (header or menu bar) removes finished rows, and each row's ✕ (on hover) removes one; the statusline won't re-add them, and of the hook events only `UserPromptSubmit` and `PermissionRequest` will (an idle session still sends background events). The cleared list lives in memory; after a restart the 10-minute rule keeps idle sessions out.

Test copies (`NOTCH_PORT` set) don't read or write that file unless `NOTCH_STATE=<path>` is given.

Background work: subagents keep counting after `Stop` until their `SubagentStop`. Background shells (`run_in_background`) send no hook when they end, so they aren't tracked.

### Kept awake

`Support/Caffeine.swift` reads power assertions (`IOPMCopyAssertionsByProcess`) every 5 s on a background queue (macOS doesn't reliably post `com.apple.system.powermanagement.assertions` when an app like Amphetamine adds one). It reports Amphetamine, KeepingYouAwake, Caffeine, Theine, Lungo, Owly, or a `caffeinate` process. Claude Code runs its own `caffeinate -i` while working; those are skipped by checking the parent's executable path (the process itself is named after its version, e.g. "2.1.332").

### Weather (Nib's outfit)

`UI/Outfit.swift` asks `https://wttr.in/?format=%t|%x&m` for the temperature and a condition symbol (`o` sun, `/` rain, `*` snow, other cloud or fog). wttr.in places you by IP address; no location or other data is sent. It runs only when a Mascot appears, at most once an hour. Any failure leaves the weather unknown, and Nib then dresses by the time and the weekday.

### Statusline (`/status`)

`install.sh` adds one line to `~/.claude/statusline-command.sh` that forwards the statusline JSON in the background. It also sends `X-Term`/`X-Prog` headers like the hooks, so sessions discovered from the statusline still focus the right herdr pane. Used fields: `session_id`, `context_window.used_percentage`, `rate_limits.five_hour|seven_day.{used_percentage,resets_at}`.

### Transcripts (token history)

`Tokens` walks `~/.claude/projects/**/*.jsonl` modified in the last 31 days when the token view opens. Per file it remembers the byte offset, so later scans only read what's new. Lines are read in 4 MB chunks inside `autoreleasepool` (the read itself must be inside the pool, or every chunk lives until the scan ends); only lines containing `"usage"` are touched, and only the `usage` object is JSON-parsed (other fields are pulled from the bytes). Only assistant lines with a `msg_` id count: Agent tool results also carry a usage object, but those tokens are already in the subagent's own transcript. Streamed replies repeat their usage, so entries are de-duplicated by a hash of `message.id + requestId`, kept per day (a resumed session also copies earlier messages into its new file). Lines dated before the window are skipped and old days' hashes are dropped with the totals; storing the strings forever used to cost ~90 MB. Days older than the window are dropped after each scan. Agent worktrees (`<repo>/.claude/worktrees/<name>`) count toward the repo. Total = input + cache creation + cache read + output. Usage is bucketed per day and project, and per day and hour (for the sparkline).

## Server

`Server` is a minimal HTTP/1.1 server on `NWListener`, bound to `127.0.0.1` only. One request per connection (`Connection: close`). It reads until the headers and `Content-Length` body are complete, routes `/event` and `/status`, and always answers 200. Everything runs on the main queue, so `Store` needs no locking.

Hardening:

- Requests with an `Origin` header are ignored, so web pages can't post fake sessions or cards (browsers always send `Origin` on cross-site POSTs; hooks and curl don't).
- Requests over 4 MB are dropped; connections that don't finish a request in 10 s are closed (held ones are exempt).
- A taken port is reported through the listener's state handler; the app then exits 0 so a second copy never lingers.
- Header values that arrive empty or as a literal `$VAR` (unset env var) are ignored.
- Only `POST` with a loopback (or missing) `Host` header is accepted, which also blocks DNS rebinding.
- `X-Term` must look like a terminal id (`[A-Za-z0-9._:-]`, at most 128 characters, not starting with `-`) before it is passed to `herdr-app`.

### Approval cards can't be disguised

The card is the security boundary: what you approve must be what you see.

- Cards render from the raw tool input, not a summary. Bash shows the full command (scrolling, never truncated); file tools show the full path (`..` resolved, home as `~`) and a wrapped diff; other tools show their whole input as JSON.
- `revealed()` makes hidden text visible: long runs of spaces and blank lines are collapsed into a visible count, and bidi overrides, zero-width and control characters show as `⟨U+XXXX⟩`.
- `dangerouslyDisableSandbox` and `replace_all` get visible warnings.
- Approve, Send and answer options ignore clicks for 0.6 s after a card appears or moves, so a card sliding under the pointer can't catch a click meant for something else.
- Requests over 200 KB can only be denied or handed to the terminal. Diffs over 3000 lines skip the line-matching step.
- Plan links are clickable only for http and https.

## Window and input

- One borderless, non-activating `NSPanel` (640x760) at the top center of the notched screen, level `statusBar + 1`, on all Spaces. It never resizes; SwiftUI animates the black shape inside it.
- `ignoresMouseEvents` is on except while the pointer is over the shape, so the menu bar under the transparent area keeps working.
- Hover runs on mouse events: a global monitor (pointer over other apps) and a local one (over our panel, which has `acceptsMouseMovedEvents`). A resting pointer sends no events, so while an open or close decision is pending a 60 Hz timer runs, then stops. Idle cost is zero wakeups.
- Hit-testing uses the shape's **target** size (reported via a preference), not the animating one, so the zone never shrinks under the pointer mid-animation.
- Notch size comes from `NSScreen.safeAreaInsets.top` and `auxiliaryTopLeft/RightArea`. Macs without a notch get a 180x24 stand-in. `App.layout()` runs again on `didChangeScreenParametersNotification` (lid opened, display unplugged, resolution changed).
- Looping animations read the `live` environment value; the invisible panel content sets it to false while closed so nothing animates unseen.
- Anything that loops while the notch is closed (spinner, pulse dot, glow, scrolling name) is a Core Animation layer in `UI/Ambient.swift`. SwiftUI repeating animations are recomputed by the app every frame (a lone spinner cost ~4% CPU); CA layers are animated by the render server. Measured: closed with agents working 0.7% CPU, closed with one waiting 1.6%, idle 0%.
- SwiftUI-driven motion (shimmer, mascot) only runs while the panel is open.

## Jumping to a session

- herdr: `X-Term` carries `HC_TERMINAL_ID`; the app runs `herdr-app do agent.focus --terminal <id>` and activates `dev.herdr.app`.
- Anything else: activate the app named by `TERM_PROGRAM` (Ghostty, iTerm, VS Code, Terminal, Warp).

## Files

```
Package.swift
install.sh                    hooks, statusline, bundle, LaunchAgent; --check, --uninstall
scripts/deploy.sh             universal (arm64 + x86_64) build, swap the binary in, restart, verify
scripts/make-icon.swift       renders the app icon
Resources/AppIcon.icns
Sources/Notch/
  main.swift                  bootstrap
  App/                        AppDelegate (window, pointer tracking, dev flags), MenuBar
  Model/                      Session/Approval/Limit, Store (all session state), Tokens
  Server/                     HTTP server
  Support/                    git, process, Claude process registry (ClaudeProcess), keep-awake, tool-activity descriptions
  UI/                         NotchView, RequestCard, Row, TokensView (sparkline, heatmap), DiffView (diff + command
                              coloring), Mascot (Nib), Outfit (Nib's clothes, weather), MenuIcon (menu bar glyph), Ambient (Core Animation loops), Effects (shimmer, haptics), Components
docs/                         TECH.md (this), DESIGN.md
```

## Install

`install.sh` is safe to re-run:

1. Backs up `~/.claude/settings.json` to `settings.json.bak-notch-<timestamp>`, then rewrites our hook entries with `jq` (removing older Notch entries first). Other hooks are untouched.
2. Adds the statusline forwarding line once (marked `# notch`). With no `statusLine` in settings at all, it first creates a minimal one (`~/.claude/statusline-notch.sh`, prints the folder name), which `--uninstall` removes again.
3. Writes `~/Applications/Notch.app/Contents/Info.plist` (`LSUIElement`) and `~/Library/LaunchAgents/dev.notch.plist` (`RunAtLoad`, `KeepAlive` only on crash so Quit sticks).
4. Runs `scripts/deploy.sh`: release build, `bootout` + kill any stray copy, move the new binary into place, ad-hoc sign, `bootstrap` (retried: `bootout` finishes asynchronously), then checks the running process is the bundle's binary.

Deploy stops and starts rather than `launchctl kickstart -k`, which can leave a copy launchd doesn't track running the old binary. The new binary is moved into place rather than copied over the old one: writing into a running binary's file can get it killed for an invalid code signature.

`./install.sh --check` changes nothing and reports: app installed, running from the bundle, answering on the port, newer build not yet deployed, every hook present (and the held ones current), statusline line current, and how many running Claude sessions are in herdr panes. `./install.sh --uninstall` removes only Notch's hook entries (backing up settings first), the statusline line, the app, the login item and saved sessions. It also finds the statusline script from `statusLine.command` in settings and prints the line to add by hand if it can't.

The menu bar's "Open at Login" adds or removes that plist.

### Icon

```sh
swift scripts/make-icon.swift /tmp/icon.png
mkdir /tmp/AppIcon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s /tmp/icon.png --out /tmp/AppIcon.iconset/icon_${s}x${s}.png
  sips -z $((s*2)) $((s*2)) /tmp/icon.png --out /tmp/AppIcon.iconset/icon_${s}x${s}@2x.png
done
iconutil -c icns /tmp/AppIcon.iconset -o Resources/AppIcon.icns
```

## Known limits

- Sessions leave only on `SessionEnd`; a killed terminal's row lingers until the 12 h prune.
- At most two request cards show at once; the rest wait behind a "+N more" line.
- Reinstalling turns "Open at Login" back on.
- Any local process can post fake sessions and cards (there is no shared secret). A fake card's Approve only answers the attacker's own connection.
- Sessions started before the app launched appear on their next event.
- Token history shows tokens, not cost.
