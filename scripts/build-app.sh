#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
app_path="$PWD/build/DockMate.app"
mkdir -p "$app_path/Contents/MacOS"
mkdir -p "$app_path/Contents/Resources"
cp "$bin_dir/DockMate" "$app_path/Contents/MacOS/DockMate"
cp Resources/Info.plist "$app_path/Contents/Info.plist"
cp Resources/AppIcon.icns Resources/MenuBarIcon.png Resources/MenuBarIcon@2x.png "$app_path/Contents/Resources/"
plutil -lint "$app_path/Contents/Info.plist"
if [[ -n "${DOCKMATE_SIGN_IDENTITY:-}" && "$DOCKMATE_SIGN_IDENTITY" != "-" ]]; then
    codesign --force --options runtime --timestamp --sign "$DOCKMATE_SIGN_IDENTITY" "$app_path"
else
    codesign --force --sign - "$app_path"
fi
codesign --verify --strict "$app_path"
printf 'Built %s\n' "$app_path"
