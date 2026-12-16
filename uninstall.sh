#!/bin/bash
# rc-keeper'ı tamamen kaldırır: servis, araçtaki tmux oturumları, kopyalanan betik,
# ayar, durum ve kayıtlar. Claude Code'un kendi dosyalarına (~/.claude) dokunmaz.
set -uo pipefail

LABEL="local.rc-keeper"
APP_DIR="$HOME/Library/Application Support/rc-keeper"
BIN_LINK="$HOME/.local/bin/rc-keeper"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
CONFIG_DIR="$HOME/.config/rc-keeper"
STATE_DIR="$HOME/.local/state/rc-keeper"
LOG_DIR="$HOME/Library/Logs/rc-keeper"

# Menü çubuğu uygulaması: kapat, giriş öğesini sil, uygulamayı kaldır.
APP_PATH="$(cat "$APP_DIR/app-path" 2>/dev/null || true)"
pkill -x "RC Keeper" 2>/dev/null || true
if [[ -n "$APP_PATH" && -d "$APP_PATH" ]]; then
  "$APP_PATH/Contents/MacOS/RC Keeper" --unregister-login-item 2>/dev/null || true
  rm -rf "$APP_PATH" && echo "Menü çubuğu uygulaması kaldırıldı."
fi
defaults delete local.rc-keeper.menubar 2>/dev/null || true
rm -rf "${TMPDIR:-/tmp}/rc-keeper"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null && echo "Servis durduruldu." || true
# bootout eşzamansız: servis tamamen inmeden dosyaları silersek yeniden yazabilir.
for _ in $(seq 1 30); do
  launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || pgrep -f "rc-keeper/rc-keeper run" >/dev/null || break
  sleep 0.5
done

TMUX_BIN="$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("tmux_path",""))' \
  "$CONFIG_DIR/config.json" 2>/dev/null || true)"
[[ -x "${TMUX_BIN:-}" ]] || TMUX_BIN="$(command -v tmux 2>/dev/null || true)"
if [[ -n "$TMUX_BIN" ]]; then
  "$TMUX_BIN" -L rc-keeper kill-server 2>/dev/null && echo "Araçtaki oturumlar kapatıldı." || true
fi
rm -f "${TMUX_TMPDIR:-/private/tmp}/tmux-$(id -u)/rc-keeper"

CREATED_DIRS="$(cat "$APP_DIR/created-dirs" 2>/dev/null || true)"
rm -f "$PLIST"
if [[ -L "$BIN_LINK" ]]; then rm -f "$BIN_LINK"; fi
rm -rf "$APP_DIR" "$CONFIG_DIR" "$STATE_DIR" "$LOG_DIR"
# Kurulumun oluşturduğu üst klasörler, boş kaldıysa (en derindekiler önce).
printf '%s\n' "$CREATED_DIRS" | sort -r | while read -r d; do
  [[ -n "$d" ]] && rmdir "$d" 2>/dev/null || true
done

echo "rc-keeper kaldırıldı. (tmux Homebrew paketi duruyor; istersen: brew uninstall tmux)"
