#!/bin/bash
set -euo pipefail
app="${1:?Missing app}"
identity="${2:?Missing identity}"
args=(--force --sign "$identity")
if [[ "$identity" != - ]]; then
    args+=(--options runtime --timestamp --keychain "${3:?Missing signing keychain}")
fi

# Hardened runtime requires the embedded framework and its helpers to share our team.
framework="$app/Contents/Frameworks/Sparkle.framework"
inner="$framework/Versions/B"
for component in "$inner"/XPCServices/*.xpc "$inner"/Autoupdate "$inner"/Updater.app "$framework"; do
    codesign "${args[@]}" "$component"
done
codesign "${args[@]}" --entitlements Resources/Snapquill.entitlements "$app"
codesign --verify --deep --strict "$app"
