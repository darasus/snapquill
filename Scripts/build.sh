#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="dist/Snapquill.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Snapquill" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
swift Scripts/icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
