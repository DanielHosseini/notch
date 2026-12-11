#!/bin/bash
# Builds Notch, wires it into Claude Code (hooks + statusline), and starts it at login.
# Re-runnable. Backs up ~/.claude/settings.json first. See docs/TECH.md.
#
#   ./install.sh              install or update
#   ./install.sh --check      is everything wired and running? (changes nothing)
#   ./install.sh --uninstall  remove the hooks, statusline line, app, login item and saved sessions
set -euo pipefail
cd "$(dirname "$0")"
BASE=http://127.0.0.1:47474
SETTINGS=~/.claude/settings.json
APP=~/Applications/Notch.app
PLIST=~/Library/LaunchAgents/dev.notch.plist
DATA=~/Library/Application\ Support/Notch
OWN_SL=~/.claude/statusline-notch.sh
MODE=${1:-install}

command -v jq >/dev/null || { echo "install.sh needs jq (brew install jq)"; exit 1; }

# The statusline script named in settings.json, if it's a file we can edit.
statusline_script() {
  local sl
  sl=$(jq -r '.statusLine.command // empty' "$SETTINGS" 2>/dev/null | awk '{print $NF}')
  sl=${sl/#\~/$HOME}
  [ -n "$sl" ] && [ -f "$sl" ] && echo "$sl"
}

# Our hook entries are the ones whose URL starts with $BASE.
JQ_OURS='def ours: ((.hooks[0].url // "") | startswith($base));'

# settings.json can hold secrets (env, apiKeyHelper): the backup keeps its mode (cp -p), and the
# rewritten file is created owner-only.
backup_settings() { cp -p "$SETTINGS" "$SETTINGS.bak-notch-$(date +%Y%m%d%H%M%S)"; }

# --- Check ---------------------------------------------------------------------
if [ "$MODE" = "--check" ]; then
  ok() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
  bad() { printf '  \033[31m✗\033[0m %s\n' "$1"; FAIL=1; }
  FAIL=0
  echo "App"
  [ -x "$APP/Contents/MacOS/Notch" ] && ok "installed at $APP" || bad "not installed (run ./install.sh)"
  [ -f "$PLIST" ] && ok "starts at login" || bad "no login item ($PLIST)"
  PID=$(pgrep -x Notch || true)
  if [ -n "$PID" ]; then
    [ "$(ps -o comm= -p "$PID")" = "$APP/Contents/MacOS/Notch" ] && ok "running (pid $PID)" \
      || bad "a copy is running from $(ps -o comm= -p "$PID"), not the app bundle"
  else bad "not running (scripts/deploy.sh starts it)"; fi
  [ "$(curl -s -o /dev/null -w '%{http_code}' -m 2 -X POST -d '{}' "$BASE/status")" = 200 ] \
    && ok "answering on $BASE" || bad "nothing answering on $BASE"
  BUILT=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path 2>/dev/null)/Notch
  if [ -f "$BUILT" ] && [ "$BUILT" -nt "$APP/Contents/MacOS/Notch" ]; then
    bad "a newer build exists than the installed app (scripts/deploy.sh)"
  fi

  echo "Claude Code"
  if [ -f "$SETTINGS" ]; then
    for ev in SessionStart SessionEnd UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure Stop SubagentStart SubagentStop PermissionRequest; do
      n=$(jq --arg base "$BASE" --arg ev "$ev" "$JQ_OURS"' [(.hooks[$ev] // [])[] | select(ours)] | length' "$SETTINGS")
      [ "$n" -gt 0 ] || bad "no hook for $ev"
    done
    held=$(jq --arg base "$BASE" "$JQ_OURS"' [(.hooks.PermissionRequest // [])[] | select(ours) | select(.hooks[0].url | endswith("hold=1"))] | length' "$SETTINGS")
    [ "$held" -ge 1 ] && ok "hooks wired (approvals answerable from the notch)" || bad "approval hook is old: run ./install.sh"
    held_q=$(jq --arg base "$BASE" "$JQ_OURS"' [(.hooks.PreToolUse // [])[] | select(ours) | select(.hooks[0].url | endswith("hold=1"))] | length' "$SETTINGS")
    [ "$held_q" = 0 ] || bad "old held question hook still present (questions wait in the notch): run ./install.sh"
    [ "$(jq --arg base "$BASE" "$JQ_OURS"' [(.hooks.Notification // [])[] | select(ours)] | length' "$SETTINGS")" = 0 ] \
      || bad "old Notification hook still present: run ./install.sh"
  else bad "no $SETTINGS"; fi
  if SL=$(statusline_script); then
    grep -q 'X-Term.*# notch$' "$SL" && ok "statusline forwards to the app ($SL)" \
      || bad "statusline line missing or old in $SL: run ./install.sh"
  else bad "no statusline script: context % and plan limits won't show"; fi

  echo "Sessions"
  live=0 herdr=0
  for f in ~/.claude/sessions/*.json; do
    [ -f "$f" ] || continue
    pid=$(jq -r '.pid // empty' "$f")
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || continue
    live=$((live + 1))
    ps -E -o command= -p "$pid" 2>/dev/null | grep -q 'HC_TERMINAL_ID=' && herdr=$((herdr + 1))
  done
  ok "$live Claude sessions running, $herdr in herdr panes (click to focus works for those)"
  [ "$FAIL" = 0 ] && echo "All good." || { echo "Some checks failed."; exit 1; }
  exit 0
fi

# --- Uninstall -----------------------------------------------------------------
if [ "$MODE" = "--uninstall" ]; then
  launchctl bootout gui/$(id -u)/dev.notch 2>/dev/null || true
  pkill -x Notch 2>/dev/null || true
  rm -f "$PLIST"
  rm -rf "$APP" "$DATA"
  if [ -f "$SETTINGS" ]; then
    umask 077
    backup_settings
    jq --arg base "$BASE" "$JQ_OURS"'
      .hooks = ((.hooks // {}) | with_entries(.value |= map(select(ours | not))) | with_entries(select(.value != [])))
      | if .hooks == {} then del(.hooks) else . end
    ' "$SETTINGS" > "$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"
    umask 022
  fi
  if SL=$(statusline_script); then sed -i '' '/# notch$/d' "$SL"; fi
  if [ "$(jq -r '.statusLine.command // empty' "$SETTINGS" 2>/dev/null)" = "$OWN_SL" ]; then # the one we made
    (umask 077; jq 'del(.statusLine)' "$SETTINGS" > "$SETTINGS.tmp") && mv "$SETTINGS.tmp" "$SETTINGS"; rm -f "$OWN_SL"
  fi
  echo "Notch removed: hooks, statusline line, app, login item and saved sessions."
  echo "Your other settings are untouched (backup: $SETTINGS.bak-notch-*)."
  exit 0
fi

[ "$MODE" = install ] || { echo "Usage: ./install.sh [--check | --uninstall]"; exit 1; }

# --- Hooks -------------------------------------------------------------------
# HTTP hooks: Claude Code POSTs straight to the app, no process per event. If the app is
# down the hook fails as a non-blocking error and Claude carries on.
# Fast entries get a 3 s timeout so a hung app can't stall tool calls. Requests the user
# answers from the notch go to /event?hold=1 with a long timeout.
umask 077
mkdir -p ~/.claude
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
backup_settings
jq --arg base "$BASE" "$JQ_OURS"'
  def entry(m; path; t): {matcher: m, hooks: [{type: "http", url: ($base + path), timeout: t,
    headers: {"X-Term": "$HC_TERMINAL_ID", "X-Prog": "$TERM_PROGRAM"},
    allowedEnvVars: ["HC_TERMINAL_ID", "TERM_PROGRAM"]}]};
  def clear(ev): .hooks[ev] = ((.hooks[ev] // []) | map(select(ours | not)));
  def add(ev; e): .hooks[ev] = (.hooks[ev] + [e]);
  def fast(ev): clear(ev) | add(ev; entry("*"; "/event"; 3));
  .hooks = (.hooks // {})
  | fast("SessionStart") | fast("SessionEnd") | fast("UserPromptSubmit")
  | fast("PostToolUse") | fast("PostToolUseFailure") | fast("Stop")
  | fast("SubagentStart") | fast("SubagentStop")
  | fast("PreToolUse")
  | clear("PermissionRequest") | add("PermissionRequest"; entry("*"; "/event?hold=1"; 600))
  | clear("Notification") | if .hooks.Notification == [] then del(.hooks.Notification) else . end
' "$SETTINGS" > "$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"
umask 022

# --- Statusline --------------------------------------------------------------
# Forward the statusline JSON (context %, rate limits) to the app, in the background.
# No statusline at all: give Claude Code a minimal one (shows the folder) so there's a script to wire.
if [ -z "$(jq -r '.statusLine.command // empty' "$SETTINGS")" ]; then
  cat > "$OWN_SL" <<'SH'
#!/bin/bash
# Minimal statusline made by Notch's install.sh (removed by --uninstall).
input=$(cat)
printf '%s' "$(basename "$PWD")"
SH
  chmod +x "$OWN_SL"
  backup_settings
  umask 077
  jq --arg c "$OWN_SL" '.statusLine = {type: "command", command: $c}' "$SETTINGS" > "$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"
  umask 022
fi
LINE='printf "%s" "$input" | curl -s -m 1 -H "Content-Type: application/json" -H "Expect:" -H "X-Term: $HC_TERMINAL_ID" -H "X-Prog: $TERM_PROGRAM" --data-binary @- '"$BASE"'/status >/dev/null 2>&1 &  # notch'
if SL=$(statusline_script) && grep -q '^input=\$(cat)' "$SL"; then
  sed -i '' '/# notch$/d' "$SL" # replace an older version of the line
  sed -i '' "/^input=\$(cat)/a\\
$LINE
" "$SL"
else
  echo "Note: statusline not wired (no script with an 'input=\$(cat)' line found)."
  echo "      Context % and plan limits need this line in your statusline script, after reading stdin into \$input:"
  echo "      $LINE"
fi

# --- App bundle and login item -----------------------------------------------------
mkdir -p "$APP/Contents"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.notch</string>
  <key>CFBundleName</key><string>Notch</string>
  <key>CFBundleExecutable</key><string>Notch</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PL
# KeepAlive only on crash, so Quit from the menu bar sticks.
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>dev.notch</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/Notch</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
PL

# Build, swap the binary in, restart, verify.
scripts/deploy.sh
echo "Notch installed. Check anytime with ./install.sh --check"
