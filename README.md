# Notch

Shows your Claude Code sessions in the MacBook notch: which are working, which are done, which have a question waiting in the terminal. Approve or deny tool requests and review plans from the notch, click a row to jump to its terminal, and see plan limits and token history.

Works with Claude Code only, in any terminal. Click-to-focus brings Ghostty, iTerm, Terminal, Warp or VS Code to the front (and focuses the exact pane in herdr).

## Install

Needs macOS 14+, Claude Code, the Xcode Command Line Tools and `jq`:

```sh
xcode-select --install   # if you don't have Swift yet
brew install jq
git clone https://github.com/DanielHosseini/notch.git && cd notch
./install.sh
```

`install.sh` builds the app on your Mac (so Gatekeeper doesn't block it), installs it to `~/Applications/Notch.app`, starts it at login, and adds its hooks to `~/.claude/settings.json` (backed up first; your other settings are untouched). Restart running Claude Code sessions so they pick up the hooks.

Context % and plan limits come from the statusline. If you already have a statusline script with an `input=$(cat)` line, the installer adds one forwarding line to it; if you have none, it sets up a minimal one. Otherwise it prints the line to add by hand.

```sh
./install.sh --check       # is everything wired and running?
git pull && ./install.sh   # update
./install.sh --uninstall   # remove hooks, statusline line, app, login item, saved sessions
```

Macs without a notch get a small bar at the top of the screen instead.

See [docs/TECH.md](docs/TECH.md) for how it works and [docs/DESIGN.md](docs/DESIGN.md) for the design.
