#!/bin/bash
# rc-keeper kurulumu: betiği iç diske kopyalar, LaunchAgent'ı kurar ve başlatır.
# Tekrar çalıştırmak güvenlidir (güncelleme için de bunu kullan).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
LABEL="local.rc-keeper"
APP_DIR="$HOME/Library/Application Support/rc-keeper"
BIN_DIR="$HOME/.local/bin"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG_DIR="$HOME/Library/Logs/rc-keeper"
CONFIG="$HOME/.config/rc-keeper/config.json"

die() { echo "Hata: $*" >&2; exit 1; }

[[ "$(uname)" == "Darwin" ]] || die "yalnızca macOS destekleniyor."
[[ -x /usr/bin/python3 ]] || die "/usr/bin/python3 yok. Önce: xcode-select --install"

find_bin() {
  local name="$1" p
  p="$(command -v "$name" 2>/dev/null || true)"
  for c in "$p" "/opt/homebrew/bin/$name" "/usr/local/bin/$name" "$HOME/.local/bin/$name" "$HOME/.claude/local/$name"; do
    [[ -n "$c" && -x "$c" ]] && { echo "$c"; return; }
  done
}
CLAUDE_BIN="$(find_bin claude)"
TMUX_BIN="$(find_bin tmux)"
[[ -n "$CLAUDE_BIN" ]] || die "claude komutu bulunamadı (Claude Code CLI kurulu olmalı)."
[[ -n "$TMUX_BIN" ]] || die "tmux bulunamadı. Kur: brew install tmux"

# launchd'de PATH eksik olur: oturumların araçları (git, node, ...) bulabilmesi için
# kullanıcının oturum açma kabuğundaki PATH'i kaydet.
LOGIN_PATH="$("${SHELL:-/bin/zsh}" -lc 'printf %s "$PATH"' 2>/dev/null || true)"
[[ -n "$LOGIN_PATH" ]] || LOGIN_PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

# Hangi üst klasörleri biz oluşturduk? uninstall.sh boşsa yalnızca bunları siler.
CREATED=()
for d in "$HOME/.local" "$HOME/.local/bin" "$HOME/.local/state" "$HOME/.config"; do
  [[ -d "$d" ]] || CREATED+=("$d")
done
mkdir -p "$HOME/.local/state" "$APP_DIR" "$BIN_DIR" "$LOG_DIR" "$HOME/Library/LaunchAgents" "$(dirname "$CONFIG")"
# İç diske kopyala: proje harici diskteyse de açılışta çalışsın.
install -m 755 "$HERE/rc-keeper" "$APP_DIR/rc-keeper"
ln -sfn "$APP_DIR/rc-keeper" "$BIN_DIR/rc-keeper"
[[ -f "$APP_DIR/created-dirs" ]] || printf '%s\n' "${CREATED[@]+"${CREATED[@]}"}" > "$APP_DIR/created-dirs"

/usr/bin/python3 - "$PLIST" "$APP_DIR/rc-keeper" "$LOG_DIR" "$LOGIN_PATH" "$CONFIG" "$CLAUDE_BIN" "$TMUX_BIN" "$LABEL" <<'PY'
import json, os, plistlib, sys
plist, prog, logdir, path, config, claude, tmux, label = sys.argv[1:9]
with open(plist, "wb") as f:
    plistlib.dump({
        "Label": label,
        "ProgramArguments": ["/usr/bin/python3", prog, "run"],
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

# Eski sürüm yüklüyse kaldır ve tamamen inmesini bekle (bootout eşzamansız).
if launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  for _ in $(seq 1 30); do
    launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || break
    sleep 0.5
  done
fi
launchctl bootstrap "gui/$(id -u)" "$PLIST"

# Menü çubuğu uygulaması (isteğe bağlı: Swift derleyicisi yoksa atlanır).
APP_NAME="RC Keeper.app"
if [[ "${RC_KEEPER_NO_APP:-}" != "1" ]] && command -v swiftc >/dev/null 2>&1; then
  if "$HERE/app/build-app.sh" >/dev/null; then
    if [[ -w /Applications ]]; then APPS=/Applications; else APPS="$HOME/Applications"; mkdir -p "$APPS"; fi
    pkill -x "RC Keeper" 2>/dev/null || true
    rm -rf "$APPS/$APP_NAME"
    ditto "$HERE/app/build/$APP_NAME" "$APPS/$APP_NAME"
    echo "$APPS/$APP_NAME" > "$APP_DIR/app-path"
    open "$APPS/$APP_NAME"
    echo "Menü çubuğu uygulaması kuruldu: $APPS/$APP_NAME"
  else
    echo "Uyarı: menü çubuğu uygulaması derlenemedi; servis yine de çalışıyor." >&2
  fi
else
  echo "Menü çubuğu uygulaması atlandı (swiftc yok ya da RC_KEEPER_NO_APP=1)."
fi

echo "rc-keeper kuruldu ve başlatıldı."
echo "  komut:   $BIN_DIR/rc-keeper  (PATH'te değilse ~/.local/bin'i PATH'e ekle)"
echo "  ayar:    $CONFIG"
echo "  kayıt:   $LOG_DIR/rc-keeper.log"
echo "  claude:  $CLAUDE_BIN"
echo "  tmux:    $TMUX_BIN"
echo
echo "Elle yapman gerekenler (açılışta kendiliğinden çalışması için):"
echo "  - System Settings > Users & Groups > Automatically log in as (FileVault açıksa yok;"
echo "    o zaman yeniden başlatmadan sonra bir kez şifre girmen gerekir)."
echo "  - System Settings > Energy: uykuyu kapat, 'Start up automatically after a power failure' aç."
echo
echo "Durum: rc-keeper status"
