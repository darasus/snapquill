#!/bin/bash
# Package the two bundles produced by build.sh. Local packaging can use ad hoc signing.
set -euo pipefail
set +x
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

if [[ "${REQUIRE_SIGNING:-false}" == true || -n "${MAC_CSC_LINK:-}${MAC_CSC_KEY_PASSWORD:-}${APPLE_ID:-}${APPLE_TEAM_ID:-}${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
    if [[ -z "${MAC_CSC_LINK:-}" || -z "${APPLE_ID:-}" || -z "${APPLE_TEAM_ID:-}" || -z "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
        echo "Missing signing credentials. Run Scripts/setup-signing.sh to configure this repository." >&2
        exit 1
    fi
    keychain="$work/signing.keychain-db"
    password="$(openssl rand -base64 24)"
    security create-keychain -p "$password" "$keychain"
    security set-keychain-settings -lut 7200 "$keychain"
    security unlock-keychain -p "$password" "$keychain"
    printf '%s' "$MAC_CSC_LINK" | base64 -D > "$work/cert.p12"
    security import "$work/cert.p12" -k "$keychain" -P "${MAC_CSC_KEY_PASSWORD:-}" -T /usr/bin/codesign
    unlink "$work/cert.p12"
    security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
    # Include the imported certificate in the ephemeral runner's search list.
    if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
        keychains=()
        while IFS= read -r entry; do
            keychains+=("$entry")
        done < <(security list-keychains -d user | sed -E 's/^[[:space:]]*"//; s/"$//')
        security list-keychains -d user -s "$keychain" "${keychains[@]}"
    fi
    identity="$(security find-identity -v -p codesigning "$keychain" |
        awk -v team="($APPLE_TEAM_ID)" '/"Developer ID Application:/ && index($0,team) { print $2; exit }')"
    [[ -n "$identity" ]] || { echo "Missing Developer ID Application identity for this team" >&2; exit 1; }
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
        codesign --verify --strict "$dmg"
        result="$work/notarization-$arch.plist"
        xcrun notarytool submit "$dmg" --wait --apple-id "$APPLE_ID" \
            --password "$APPLE_APP_SPECIFIC_PASSWORD" --team-id "$APPLE_TEAM_ID" \
            --output-format plist > "$result"
        echo "Apple submission for $arch: $(plutil -extract id raw "$result")"
        if [[ "$(plutil -extract status raw "$result")" != Accepted ]]; then
            echo "Apple did not accept $dmg. Stopping publication." >&2
            exit 1
        fi
        xcrun stapler staple "$dmg"
        xcrun stapler staple "$app"
        xcrun stapler validate "$dmg"
        xcrun stapler validate "$app"
        codesign --verify --deep --strict "$app"
    fi
    ditto -c -k --keepParent "$app" "$zip"
    hdiutil verify "$dmg" >/dev/null
    unzip -tq "$zip"
done
(cd dist && shasum -a 256 Snapquill-"$version"-{arm64,x64}.{dmg,zip} > SHA256SUMS.txt)
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then echo "signed=$signed" >> "$GITHUB_OUTPUT"; fi
