#!/bin/zsh
# "RC Keeper.app" menü çubuğu uygulamasını derler: app/build/RC Keeper.app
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
    "LSUIElement": True,          # yalnızca menü çubuğunda; Dock'ta yer kaplamaz
    "LSApplicationCategoryType": "public.app-category.developer-tools",
    "NSHumanReadableCopyright": "MIT License",
}, open(sys.argv[1], "wb"))
PY

codesign --force --sign - "$APP" >/dev/null 2>&1
rm -rf build/RCKeeper-* build/make-icon build/icon.iconset
echo "Done: app/$APP"
