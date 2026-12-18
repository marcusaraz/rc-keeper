#!/bin/zsh
# Builds the "RC Keeper.app" menu bar app: app/build/RC Keeper.app
set -euo pipefail
cd "$(dirname "$0")"
APP="build/RC Keeper.app"
VERSION="$(/usr/bin/python3 ../rc-keeper --version)"

command -v swiftc >/dev/null || { echo "swiftc not found: install Xcode or the Command Line Tools (xcode-select --install)."; exit 1; }

rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon.iconset

echo "Building…"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos13 \
  -o build/RCKeeper-arm64 RCKeeperApp.swift
swiftc -O -swift-version 5 -parse-as-library -target x86_64-apple-macos13 \
  -o build/RCKeeper-x86_64 RCKeeperApp.swift
lipo -create -output "$APP/Contents/MacOS/RC Keeper" build/RCKeeper-arm64 build/RCKeeper-x86_64
# The LaunchAgent's program (see agent.swift).
swiftc -O -swift-version 5 -target arm64-apple-macos13 -o build/agent-arm64 agent.swift
swiftc -O -swift-version 5 -target x86_64-apple-macos13 -o build/agent-x86_64 agent.swift
lipo -create -output "$APP/Contents/MacOS/rc-keeper-agent" build/agent-arm64 build/agent-x86_64

echo "Drawing the icon…"
swiftc -O -o build/make-icon make-icon.swift
build/make-icon build/icon-1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon-1024.png --out build/icon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon-1024.png --out build/icon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/icon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

/usr/bin/python3 - "$APP/Contents/Info.plist" "$VERSION" <<'PY'
import plistlib, sys
plistlib.dump({
    "CFBundleName": "RC Keeper",
    "CFBundleDisplayName": "RC Keeper",
    "CFBundleIdentifier": "local.rc-keeper.menubar",
    "CFBundleExecutable": "RC Keeper",
    "CFBundleIconFile": "AppIcon",
    "CFBundlePackageType": "APPL",
    "CFBundleShortVersionString": sys.argv[2],
    "CFBundleVersion": sys.argv[2],
    "LSMinimumSystemVersion": "13.0",
    "LSUIElement": True,          # menu bar only; no Dock icon
    "LSApplicationCategoryType": "public.app-category.developer-tools",
    "NSHumanReadableCopyright": "MIT License",
}, open(sys.argv[1], "wb"))
PY

# Ad-hoc signature by default. macOS ties the folder access you allow to this signature,
# so with an ad-hoc one you allow it again after each rebuild. A stable identity avoids
# that: RC_KEEPER_SIGN_IDENTITY="Developer ID Application: …" app/build-app.sh, or put
# the identity's name in ~/.config/rc-keeper/sign-identity to use it on every build.
SIGN_FILE="$HOME/.config/rc-keeper/sign-identity"
SIGN="${RC_KEEPER_SIGN_IDENTITY:-}"
[[ -z "$SIGN" && -f "$SIGN_FILE" ]] && SIGN="$(head -n1 "$SIGN_FILE")"
SIGN="${SIGN:--}"
echo "Signing with: $([[ "$SIGN" == "-" ]] && echo ad-hoc || echo "$SIGN")"
codesign --force --sign "$SIGN" --identifier local.rc-keeper.agent "$APP/Contents/MacOS/rc-keeper-agent" >/dev/null
codesign --force --sign "$SIGN" "$APP" >/dev/null
rm -rf build/RCKeeper-* build/agent-* build/make-icon build/icon.iconset
echo "Done: app/$APP"
