#!/bin/bash
# Builds the release binary and swaps it into ~/Applications/Notch.app, then restarts the app
# through launchd and checks the new copy is the one running. No settings changes (install.sh
# does those, and calls this at the end).
#
# Stop-then-start on purpose: `launchctl kickstart -k` can leave an old copy running when that
# copy isn't the one launchd tracks.
set -euo pipefail
cd "$(dirname "$0")/.."
APP=~/Applications/Notch.app
BIN="$APP/Contents/MacOS/Notch"
PLIST=~/Library/LaunchAgents/dev.notch.plist
DOMAIN=gui/$(id -u)

[ -f "$PLIST" ] || { echo "Not installed yet: run ./install.sh"; exit 1; }
# Universal (Apple Silicon + Intel). Where it lands depends on the toolchain, so ask.
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}" # an x86_64 "deprecated" warning is expected
BUILT=$(swift build -c release "${ARCHS[@]}" --show-bin-path)/Notch
[ "$(lipo -archs "$BUILT")" = "x86_64 arm64" ] || { echo "Build failed or not universal: $BUILT"; exit 1; }

launchctl bootout "$DOMAIN/dev.notch" 2>/dev/null || true
pkill -x Notch 2>/dev/null || true # a copy launchd doesn't track (started by hand or left over)
for _ in $(seq 20); do pgrep -x Notch >/dev/null || break; sleep 0.25; done

# Never write over a running binary: macOS caches its code signature and may kill it.
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILT" "$BIN.new" && mv -f "$BIN.new" "$BIN"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

for _ in 1 2 3 4 5; do launchctl bootstrap "$DOMAIN" "$PLIST" 2>/dev/null && break; sleep 1; done # bootout finishes async
for _ in $(seq 20); do pgrep -x Notch >/dev/null && break; sleep 0.25; done
PID=$(pgrep -x Notch || true)
if [ -z "$PID" ]; then echo "Notch did not start. Try: launchctl print $DOMAIN/dev.notch"; exit 1; fi
if [ "$(ps -o comm= -p "$PID")" != "$BIN" ]; then echo "Running copy is not $BIN (pid $PID)"; exit 1; fi
echo "Notch running (pid $PID)."
