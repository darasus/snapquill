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

swift build "${args[@]}" --force-resolved-versions
bin="$(swift build "${args[@]}" --show-bin-path)"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Snapquill" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Frameworks"
ditto "$bin/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE"
if [[ $# -gt 0 ]]; then
    [[ "$(lipo -archs "$app/Contents/MacOS/Snapquill")" == "$cpu" ]] || {
        echo "Expected a $cpu binary" >&2; exit 1
    }
    plutil -replace SUFeedURL -string "https://github.com/darasus/snapquill/releases/latest/download/appcast-$1.xml" "$app/Contents/Info.plist"
    for key in CFBundleShortVersionString CFBundleVersion; do
        plutil -replace "$key" -string "$version" "$app/Contents/Info.plist"
    done
else
    # macOS associates a screen recording grant with both the bundle ID and
    # signing requirement. An ad hoc build cannot share the release's grant.
    plist="$app/Contents/Info.plist"
    plutil -replace CFBundleURLTypes.0.CFBundleURLSchemes.0 -string snapquill-dev "$plist"
    plutil -replace CFBundleIdentifier -string org.snapquill.Snapquill.dev "$plist"
    plutil -replace CFBundleName -string "Snapquill Dev" "$plist"
    plutil -insert CFBundleDisplayName -string "Snapquill Dev" "$plist"
fi
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
# Icon Composer produces a layered catalog and a legacy icon for macOS 14–15.
resources="$app/Contents/Resources"
icon_plist="$(mktemp .build/AppIcon.XXXXXXXX)"
trap 'rm -f "$icon_plist"' EXIT
rm -f "$resources/MenuBar.pdf" "$resources/AppIcon.icns" "$resources/Assets.car"
xcrun actool "$PWD/Resources/AppIcon.icon" --app-icon AppIcon \
    --platform macosx --target-device mac --minimum-deployment-target 14.0 \
    --compile "$PWD/$resources" --output-partial-info-plist "$PWD/$icon_plist" \
    --output-format human-readable-text --warnings --notices
/usr/libexec/PlistBuddy -c "Merge $icon_plist" "$app/Contents/Info.plist"
for file in Assets.car AppIcon.icns; do
    [[ -s "$resources/$file" ]] || { echo "Missing compiled icon resource $file" >&2; exit 1; }
done
./Scripts/sign-app.sh "$app" -
# Invalidate Finder’s cached icon after rebuilding a bundle in place.
touch "$app"
echo "Built $app"
