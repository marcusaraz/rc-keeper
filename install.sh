#!/bin/bash
# Installs rc-keeper: copies the script to the internal disk, installs and starts the LaunchAgent.
# Safe to run again (use it to update, too).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
LABEL="local.rc-keeper"
APP_DIR="$HOME/Library/Application Support/rc-keeper"
BIN_DIR="$HOME/.local/bin"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG_DIR="$HOME/Library/Logs/rc-keeper"
CONFIG="$HOME/.config/rc-keeper/config.json"

die() { echo "Error: $*" >&2; exit 1; }

[[ "$(uname)" == "Darwin" ]] || die "only macOS is supported."
[[ -x /usr/bin/python3 ]] || die "/usr/bin/python3 is missing. First run: xcode-select --install"

find_bin() {
  local name="$1" p
  p="$(command -v "$name" 2>/dev/null || true)"
  for c in "$p" "/opt/homebrew/bin/$name" "/usr/local/bin/$name" "$HOME/.local/bin/$name" "$HOME/.claude/local/$name"; do
    [[ -n "$c" && -x "$c" ]] && { echo "$c"; return; }
  done
}
CLAUDE_BIN="$(find_bin claude)"
TMUX_BIN="$(find_bin tmux)"
[[ -n "$CLAUDE_BIN" ]] || die "the claude command was not found (install the Claude Code CLI)."
[[ -n "$TMUX_BIN" ]] || die "tmux was not found. Install it: brew install tmux"

# launchd's PATH is minimal: save the PATH of the user's login shell so that
# sessions can find their tools (git, node, ...).
LOGIN_PATH="$("${SHELL:-/bin/zsh}" -lc 'printf %s "$PATH"' 2>/dev/null || true)"
[[ -n "$LOGIN_PATH" ]] || LOGIN_PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

# Which parent folders did we create? uninstall.sh removes only these, and only if empty.
CREATED=()
for d in "$HOME/.local" "$HOME/.local/bin" "$HOME/.local/state" "$HOME/.config"; do
  [[ -d "$d" ]] || CREATED+=("$d")
done
mkdir -p "$HOME/.local/state" "$APP_DIR" "$BIN_DIR" "$LOG_DIR" "$HOME/Library/LaunchAgents" "$(dirname "$CONFIG")"
# Copy to the internal disk so it runs at login even if the project lives on an external disk.
install -m 755 "$HERE/rc-keeper" "$APP_DIR/rc-keeper"
ln -sfn "$APP_DIR/rc-keeper" "$BIN_DIR/rc-keeper"
[[ -f "$APP_DIR/created-dirs" ]] || printf '%s\n' "${CREATED[@]+"${CREATED[@]}"}" > "$APP_DIR/created-dirs"

# Menu bar app (optional: skipped without a Swift compiler).
APP_NAME="RC Keeper.app"
AGENT=""
if [[ "${RC_KEEPER_NO_APP:-}" != "1" ]] && command -v swiftc >/dev/null 2>&1; then
  if "$HERE/app/build-app.sh" >/dev/null; then
    if [[ -w /Applications ]]; then APPS=/Applications; else APPS="$HOME/Applications"; mkdir -p "$APPS"; fi
    pkill -x "RC Keeper" 2>/dev/null || true
    rm -rf "$APPS/$APP_NAME"
    ditto "$HERE/app/build/$APP_NAME" "$APPS/$APP_NAME"
    echo "$APPS/$APP_NAME" > "$APP_DIR/app-path"
    AGENT="$APPS/$APP_NAME/Contents/MacOS/rc-keeper-agent"
    echo "Menu bar app installed: $APPS/$APP_NAME"
  else
    echo "Warning: the menu bar app did not build; the service runs anyway." >&2
  fi
else
  echo "Menu bar app skipped (no swiftc, or RC_KEEPER_NO_APP=1)."
fi

# Which program did the loaded service run? (See app/agent.swift for why it matters.)
OLD_PROGRAM="$(/usr/bin/python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb"))["ProgramArguments"][0])' "$PLIST" 2>/dev/null || true)"

/usr/bin/python3 - "$PLIST" "$APP_DIR/rc-keeper" "$LOG_DIR" "$LOGIN_PATH" "$CONFIG" "$CLAUDE_BIN" "$TMUX_BIN" "$LABEL" "$AGENT" <<'PY'
import json, os, plistlib, sys
plist, prog, logdir, path, config, claude, tmux, label, agent = sys.argv[1:10]
# With the menu bar app, launchd runs its signed agent, so macOS can grant RC Keeper
# access to ~/Documents and external disks. Without it, Python runs the script directly.
args = [agent] if agent else ["/usr/bin/python3", prog, "run"]
with open(plist, "wb") as f:
    plistlib.dump({
        "Label": label,
        "ProgramArguments": args,
        "AssociatedBundleIdentifiers": ["local.rc-keeper.menubar"],
        "RunAtLoad": True,
        "KeepAlive": True,
        "ThrottleInterval": 30,
        "EnvironmentVariables": {"PATH": path, "LANG": "en_US.UTF-8"},
        "StandardOutPath": os.path.join(logdir, "launchd.out.log"),
        "StandardErrorPath": os.path.join(logdir, "launchd.err.log"),
    }, f)
cfg = {}
if os.path.exists(config):
    with open(config, encoding="utf-8") as f:
        cfg = json.load(f)
cfg.setdefault("claude_path", claude)
cfg.setdefault("tmux_path", tmux)
with open(config, "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
    f.write("\n")
PY

# If an older version is loaded, unload it and wait until it is gone (bootout is asynchronous).
if launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  for _ in $(seq 1 30); do
    launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || break
    sleep 0.5
  done
fi
# tmux sessions keep the program they were started under. When the program changes,
# restart rc-keeper's tmux so the sessions come back under the new one.
NEW_PROGRAM="$(/usr/bin/python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb"))["ProgramArguments"][0])' "$PLIST")"
if [[ -n "$OLD_PROGRAM" && "$OLD_PROGRAM" != "$NEW_PROGRAM" ]]; then
  "$TMUX_BIN" -L rc-keeper kill-server 2>/dev/null && echo "rc-keeper sessions restarted under the new service program." || true
fi
launchctl bootstrap "gui/$(id -u)" "$PLIST"
[[ -n "$AGENT" ]] && open "$APPS/$APP_NAME"

echo "rc-keeper is installed and running."
echo "  command: $BIN_DIR/rc-keeper  (add ~/.local/bin to your PATH if needed)"
echo "  config:  $CONFIG"
echo "  log:     $LOG_DIR/rc-keeper.log"
echo "  claude:  $CLAUDE_BIN"
echo "  tmux:    $TMUX_BIN"
echo
echo "To have it come back by itself after a restart:"
echo "  - System Settings > Users & Groups > Automatically log in as (not available with FileVault;"
echo "    then rc-keeper starts once you log in)."
echo "  - System Settings > Energy: turn off sleep, turn on 'Start up automatically after a power failure'."
if [[ -n "$AGENT" ]]; then
  echo
  echo "If macOS asks whether RC Keeper may access your Documents folder or a removable volume,"
  echo "click Allow: sessions in those folders cannot start without it. You can check this later"
  echo "in System Settings > Privacy & Security > Files and Folders (or Full Disk Access)."
fi
echo
echo "Status: rc-keeper status"
