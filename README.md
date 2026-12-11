# Notch

Shows your Claude Code sessions in the MacBook notch: which are working, which are done, which have a question waiting in the terminal.

![Closed: two sessions working, one waiting for you](docs/images/closed.png)

Hover the notch to open it. From there you can approve or deny tool requests, review plans, click a row to jump to its terminal, and see plan limits and token history.

![Open: a Bash request to approve, the session list, and plan limits](docs/images/open.png)

The chart button in the corner switches to token history: today, 7 or 30 days, with a heatmap and your busiest projects.

![Token history: 30-day heatmap and tokens per project](docs/images/tokens.png)

Works with Claude Code only, in any terminal. Clicking a row brings Ghostty, iTerm, Terminal, Warp or VS Code to the front (and focuses the exact pane in herdr). Macs without a notch get a small bar at the top of the screen instead.

## Install

You need macOS 14 or later and Claude Code. Then, in a terminal:

1. Install Apple's command line tools (for Swift) and `jq`, if you don't have them:

   ```sh
   xcode-select --install
   brew install jq
   ```

2. Get the code and run the installer:

   ```sh
   git clone https://github.com/DanielHosseini/notch.git
   cd notch
   ./install.sh
   ```

3. Restart any Claude Code sessions that were already running, so they load the hooks.

4. Check that everything is wired up:

   ```sh
   ./install.sh --check
   ```

That's it. Notch starts at login from now on. Its menu bar icon lets you hide the notch, turn sounds or start-at-login off, and quit.

## What the installer does

- Builds the app on your Mac (so macOS doesn't block it as an unknown download) and installs it to `~/Applications/Notch.app`.
- Starts it at login (`~/Library/LaunchAgents/dev.notch.plist`).
- Adds hooks to `~/.claude/settings.json` so Claude Code tells Notch what each session is doing. It backs the file up first and leaves your other settings alone.
- Wires up the statusline (see below).

Your sessions stay on your Mac: Claude Code talks to Notch over `127.0.0.1`. The only thing Notch fetches online is the local weather from wttr.in, at most once an hour, so the mascot can dress for it.

## The statusline

Claude Code can run a script of your choice after each message to draw the line at the bottom of the terminal (`statusLine` in `~/.claude/settings.json`). It hands that script a JSON blob with the context window usage and your plan's rate limits. Notch needs those numbers for its context % and plan limits, so the installer adds one line to your statusline script that forwards the JSON to Notch in the background. Your statusline looks the same as before.

- **You have no statusline:** the installer creates a minimal one (`~/.claude/statusline-notch.sh`, shows the folder name).
- **Your script reads its input with `input=$(cat)`:** the forwarding line goes right after it.
- **Anything else:** the installer prints the line to add yourself. Without it, everything except context % and plan limits still works.

## Update and uninstall

```sh
git pull && ./install.sh   # update
./install.sh --uninstall   # remove the hooks, statusline line, app, login item and saved sessions
```

See [docs/TECH.md](docs/TECH.md) for how it works and [docs/DESIGN.md](docs/DESIGN.md) for the design.

## License

MIT, see [LICENSE](LICENSE).
