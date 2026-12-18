#!/bin/bash
# Removes rc-keeper completely: the service, its tmux sessions, the copied script,
# config, state and logs. Claude Code's own files (~/.claude) are not touched.
set -uo pipefail

LABEL="local.rc-keeper"
APP_DIR="$HOME/Library/Application Support/rc-keeper"
BIN_LINK="$HOME/.local/bin/rc-keeper"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
CONFIG_DIR="$HOME/.config/rc-keeper"
STATE_DIR="$HOME/.local/state/rc-keeper"
LOG_DIR="$HOME/Library/Logs/rc-keeper"

APP_PATH="$(cat "$APP_DIR/app-path" 2>/dev/null || true)"
pkill -x "RC Keeper" 2>/dev/null || true

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null && echo "Service stopped." || true
# bootout is asynchronous: if we delete files before the service is gone it may write them again.
for _ in $(seq 1 30); do
  launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || pgrep -f "rc-keeper/rc-keeper run|rc-keeper-agent" >/dev/null || break
  sleep 0.5
done

TMUX_BIN="$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("tmux_path",""))' \
  "$CONFIG_DIR/config.json" 2>/dev/null || true)"
[[ -x "${TMUX_BIN:-}" ]] || TMUX_BIN="$(command -v tmux 2>/dev/null || true)"
if [[ -n "$TMUX_BIN" ]]; then
  "$TMUX_BIN" -L rc-keeper kill-server 2>/dev/null && echo "rc-keeper sessions closed." || true
fi
rm -f "${TMUX_TMPDIR:-/private/tmp}/tmux-$(id -u)/rc-keeper"

# Menu bar app, removed after the service: the service runs a program inside the app.
if [[ -n "$APP_PATH" && -d "$APP_PATH" ]]; then
  "$APP_PATH/Contents/MacOS/RC Keeper" --unregister-login-item 2>/dev/null || true
  rm -rf "$APP_PATH" && echo "Menu bar app removed."
fi
defaults delete local.rc-keeper.menubar 2>/dev/null || true
# defaults leaves an empty file behind.
rm -f "$HOME/Library/Preferences/local.rc-keeper.menubar.plist"
rm -rf "${TMPDIR:-/tmp}/rc-keeper"

CREATED_DIRS="$(cat "$APP_DIR/created-dirs" 2>/dev/null || true)"
rm -f "$PLIST"
if [[ -L "$BIN_LINK" ]]; then rm -f "$BIN_LINK"; fi
rm -rf "$APP_DIR" "$CONFIG_DIR" "$STATE_DIR" "$LOG_DIR"
# Parent folders created by the installer, if empty (deepest first).
printf '%s\n' "$CREATED_DIRS" | sort -r | while read -r d; do
  [[ -n "$d" ]] && rmdir "$d" 2>/dev/null || true
done

echo "rc-keeper removed. (The tmux Homebrew package stays; to remove it: brew uninstall tmux)"
