# Notch

A macOS app that shows Claude Code sessions in the MacBook notch. It lists every session, flags questions waiting in the terminal, lets you approve or deny tool requests, review plans and jump to a session's terminal, and shows plan limits and token history.

Native Swift (SwiftUI + AppKit), built with SwiftPM. No Xcode project, no third-party dependencies.

- **[docs/TECH.md](docs/TECH.md)**: architecture, how Claude Code talks to the app (hooks, statusline, transcripts), the HTTP protocol, file layout, build and install.
- **[docs/DESIGN.md](docs/DESIGN.md)**: visual language, colors, motion, interaction rules (hover intent, two-beat open), icon.

Read TECH.md before changing hooks, the server, or `install.sh`. Read DESIGN.md before changing anything visible.

## Commands

```sh
swift build                      # debug build
swift build -c release           # release build
./install.sh                     # build, install ~/Applications/Notch.app, wire hooks + statusline, start at login
./install.sh --check             # is everything wired and running? changes nothing
./install.sh --uninstall         # remove hooks, statusline line, app, login item, saved sessions
scripts/deploy.sh                # rebuild and restart just the app (no settings changes)
swift scripts/make-icon.swift out.png   # re-render the 1024px app icon (then rebuild Resources/AppIcon.icns, see TECH.md)
```

Redeploy with `scripts/deploy.sh`, not `launchctl kickstart -k` (it can leave an old copy running). Never `cp` straight over the running binary; macOS can kill the process for an invalid code signature.

## Testing without touching your real sessions

Run a second copy on another port with dev flags, then send fake hook events with curl:

```sh
NOTCH_PORT=47475 NOTCH_OPEN=1 NOTCH_SNAPSHOT=/tmp/notch.png .build/debug/Notch &
curl -s localhost:47475/event -d '{"session_id":"a","hook_event_name":"UserPromptSubmit","cwd":"/tmp/demo","prompt":"hi"}'
```

| Env var | Effect |
|---|---|
| `NOTCH_PORT` | Listen on another port (default 47474). Also disables saving sessions, so tests can't overwrite the real `sessions.json`. |
| `NOTCH_STATE=<path>` | Save/restore sessions to this file instead (to test persistence). |
| `NOTCH_OPEN` | Start with the panel open and ignore the pointer. |
| `NOTCH_CLOSED` | Keep the panel closed and ignore the pointer (to check the closed notch, glow, marquee). |
| `NOTCH_TOKENS` | Start on the token history view. |
| `NOTCH_RANGE=1\|7\|30` | Token history range to start on. |
| `NOTCH_PROJECTS=<path>` | Read token history from this transcripts folder instead of `~/.claude/projects` (fake data for screenshots). |
| `NOTCH_OUTFIT=night\|cold\|rain\|hot\|mon…sun` | Dress Nib in that outfit regardless of time and weather. With no sessions, the empty state shows Nib at 64 pt. |
| `NOTCH_SNAPSHOT=<path>` | Write the window to a PNG every second. Use this to check UI changes; screen capture is not available to agents. |

`NOTCH_SNAPSHOT` renders the SwiftUI tree, so check both the closed and open states after a UI change.

## Rules

- **Fail open.** If the app is down, slow, or confused, Claude Code must carry on as if the hooks weren't there. Never block a hook without a way out (the card's "In terminal" button, the hook timeout, or the connection closing).
- **Hidden notch never holds a request.** When the notch is hidden, reply to PermissionRequest immediately with an empty body.
- **`~/.claude/settings.json` is the user's file.** Only `install.sh` edits it, and it backs it up first. Agents in auto mode are blocked from editing it; ask the user to run `./install.sh`.
- **Keep the main thread light.** Git calls and transcript scans run on background queues.
- **No idle work.** Nothing may tick or animate while nothing is happening: hover runs on mouse events and looping animations check the `live` environment value. Anything that loops in the closed notch must be a Core Animation layer (`UI/Ambient.swift`), not a SwiftUI repeating animation. Measure with `top -pid` on a release build after changes.
- **Only `/event?hold=1` may be held.** Fast hook entries have a 3 s timeout; holding one would stall every tool call.
- **Memory:** the transcript folder is over 1 GB. Read in chunks inside `autoreleasepool` and pull fields out of the bytes; never `JSONSerialization` a whole transcript line.
- No new dependencies. Prefer the standard library, AppKit and SwiftUI.
