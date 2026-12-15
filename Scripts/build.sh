#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# No arguments builds the local app. Release builds keep the two bundles separate.
app="dist/Snapquill.app"
args=(-c release)
if [[ $# -gt 0 ]]; then
    case "$1" in
        arm64) cpu=arm64 ;;
        x64) cpu=x86_64 ;;
        *) echo "Usage: $0 [arm64|x64 version]" >&2; exit 1 ;;
    esac
    app="dist/$1/Snapquill.app"
    version="${2:?Missing release version}"
    args+=(--arch "$cpu")
fi

swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Snapquill" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
if [[ $# -gt 0 ]]; then
    [[ "$(lipo -archs "$app/Contents/MacOS/Snapquill")" == "$cpu" ]] || {
        echo "Expected a $cpu binary" >&2; exit 1
    }
    for key in CFBundleShortVersionString CFBundleVersion; do
        plutil -replace "$key" -string "$version" "$app/Contents/Info.plist"
    done
fi
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
swift Scripts/icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
