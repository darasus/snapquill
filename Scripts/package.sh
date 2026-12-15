#!/bin/bash
# Package the two bundles produced by build.sh. The signing environment is optional.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:?Usage: ./Scripts/package.sh X.Y.Z}"
work="$(mktemp -d)"
keychain=""
cleanup() {
    if [[ -n "$keychain" ]]; then
        security delete-keychain "$keychain" || true
    fi
    # Only the private staging directory created above is removed.
    find "$work" -depth -delete
}
trap cleanup EXIT

if [[ -n "${MAC_CSC_LINK:-}${MAC_CSC_KEY_PASSWORD:-}${APPLE_ID:-}${APPLE_TEAM_ID:-}${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
    : "${MAC_CSC_LINK:?Missing Developer ID certificate}" "${APPLE_ID:?Missing Apple ID}"
    : "${APPLE_TEAM_ID:?Missing team ID}" "${APPLE_APP_SPECIFIC_PASSWORD:?Missing notarization password}"
    keychain="$work/signing.keychain-db"
    password="$(openssl rand -base64 24)"
    security create-keychain -p "$password" "$keychain"
    security set-keychain-settings -lut 7200 "$keychain"
    security unlock-keychain -p "$password" "$keychain"
    printf '%s' "$MAC_CSC_LINK" | base64 -D > "$work/cert.p12"
    security import "$work/cert.p12" -k "$keychain" -P "${MAC_CSC_KEY_PASSWORD:-}" -T /usr/bin/codesign
    unlink "$work/cert.p12"
    security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
    identity="$(security find-identity -v -p codesigning "$keychain" |
        awk '/"Developer ID Application:/ { print $2; exit }')"
    [[ -n "$identity" ]] || { echo "No valid Developer ID Application identity" >&2; exit 1; }
    signed=true
else
    echo "No signing credentials configured. Packaging ad hoc signed builds."
    signed=false
fi

for arch in arm64 x64; do
    app="dist/$arch/Snapquill.app"
    base="Snapquill-$version-$arch"
    dmg="dist/$base.dmg"
    zip="dist/$base.zip"
    if [[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" != "$version" ]]; then
        echo "Version mismatch for $app" >&2
        exit 1
    fi
    if [[ "$signed" == true ]]; then
        codesign --force --options runtime --timestamp --keychain "$keychain" --sign "$identity" "$app"
    fi
    codesign --verify --deep --strict "$app"
    mkdir "$work/$arch"
    ditto "$app" "$work/$arch/Snapquill.app"
    ln -s /Applications "$work/$arch/Applications"
    hdiutil create -volname Snapquill -srcfolder "$work/$arch" -fs HFS+ -format UDZO -ov "$dmg"
    if [[ "$signed" == true ]]; then
        codesign --force --timestamp --keychain "$keychain" --sign "$identity" "$dmg"
        xcrun notarytool submit "$dmg" --wait --apple-id "$APPLE_ID" \
            --password "$APPLE_APP_SPECIFIC_PASSWORD" --team-id "$APPLE_TEAM_ID"
        xcrun stapler staple "$dmg"
        xcrun stapler staple "$app"
        xcrun stapler validate "$dmg"
        xcrun stapler validate "$app"
    fi
    ditto -c -k --keepParent "$app" "$zip"
    hdiutil verify "$dmg" >/dev/null
    unzip -tq "$zip"
done
(cd dist && shasum -a 256 Snapquill-"$version"-{arm64,x64}.{dmg,zip} > SHA256SUMS.txt)
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then echo "signed=$signed" >> "$GITHUB_OUTPUT"; fi
