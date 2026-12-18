#!/bin/bash
# Test version selection and publishing against a temporary Git repository and fake GitHub CLI.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
if [[ ! -x "$scripts/../.build/artifacts/sparkle/Sparkle/bin/sign_update" ]]; then
    (cd "$scripts/.." && swift package resolve --force-resolved-versions)
fi
fixtures="$(mktemp -d)"
trap 'find "$fixtures" -depth -delete' EXIT
ln -s "$scripts/../.build" "$fixtures/.build"
ln -s "$scripts" "$fixtures/Scripts"
cd "$fixtures"
mkdir Resources dist
cp "$scripts/../Resources/Info.plist" Resources/
plutil -replace CFBundleShortVersionString -string 0.1.0 Resources/Info.plist
git init --quiet -b main
git config user.name "Release Test"
git config user.email "release@example.invalid"
git config commit.gpgsign false
git config tag.gpgsign false

commit() { git commit -qm test --allow-empty; }
expect_version() {
    actual="$("$scripts/release-version.sh")"
    [[ "$actual" == "$1" ]] || { echo "Expected $1, got $actual" >&2; exit 1; }
}

commit
expect_version 0.1.0
git tag v0.1.0
expect_version 0.1.0
commit
expect_version 0.1.1
git tag v0.1.9
commit
git tag v0.1.10
git tag v1.0.0-beta.1
commit
expect_version 0.1.11
plutil -replace CFBundleShortVersionString -string 0.2.0 Resources/Info.plist
expect_version 0.2.0

export GITHUB_REF=refs/heads/main GITHUB_REPOSITORY=example/test
GITHUB_SHA="$(git rev-parse HEAD)"
export GITHUB_SHA
cat > gh <<'MOCK'
#!/bin/bash
set -eu
echo "$*" >> calls
case "$1 $2" in
    "api repos/example/test/git/refs") git tag v0.2.0 ;;
    "release view") cat state ;;
    "release create") echo true > state ;;
    "release upload") [[ -f allow-upload ]] ;;
    "release edit") echo false > state ;;
    *) exit 1 ;;
esac
MOCK
chmod +x gh
export PATH="$fixtures:$PATH"
for file in dist/Snapquill-0.2.0-{arm64,x64}.{dmg,zip}; do echo fixture > "$file"; done
# Use an ephemeral signing key. Never sign test updates with the release key.
export SPARKLE_PRIVATE_KEY="$(openssl rand -base64 32)"
pub="$(swift -e '
import CryptoKit
import Foundation
let bytes = Data(base64Encoded: ProcessInfo.processInfo.environment["SPARKLE_PRIVATE_KEY"]!)!
print(try Curve25519.Signing.PrivateKey(rawRepresentation: bytes).publicKey.rawRepresentation.base64EncodedString())
')"
for arch in arm64 x64; do
    plist="dist/$arch/Snapquill.app/Contents/Info.plist"
    mkdir -p "$(dirname "$plist")"
    cp Resources/Info.plist "$plist"
    plutil -replace CFBundleVersion -string 0.2.0 "$plist"
    plutil -replace SUPublicEDKey -string "$pub" "$plist"
    plutil -replace SUFeedURL -string "https://github.com/darasus/snapquill/releases/latest/download/appcast-$arch.xml" "$plist"
    echo "$arch" >> "dist/Snapquill-0.2.0-$arch.zip"
done
"$scripts/appcasts.sh" 0.2.0
for arch in arm64 x64; do
    feed="dist/appcast-$arch.xml"
    zip="dist/Snapquill-0.2.0-$arch.zip"
    [[ "$(xmllint --xpath 'string(//enclosure/@url)' "$feed")" == "https://github.com/darasus/snapquill/releases/download/v0.2.0/${zip##*/}" ]]
    [[ "$(xmllint --xpath 'string(//enclosure/@length)' "$feed")" == "$(stat -f %z "$zip")" ]]
    [[ "$(xmllint --xpath 'string(//*[local-name()="version"])' "$feed")" == 0.2.0 ]]
    signature="$(xmllint --xpath 'string(//enclosure/@*[local-name()="edSignature"])' "$feed")"
    swift Scripts/VerifyUpdate.swift "dist/$arch/Snapquill.app/Contents/Info.plist" "$zip" "$signature"
done
if swift Scripts/VerifyUpdate.swift "$plist" dist/Snapquill-0.2.0-arm64.zip "$signature" >/dev/null; then
    echo "Accepted a mismatched update signature" >&2
    exit 1
fi
sed 's/0\.2\.0/0.3.0/g' "$feed" > modified.xml
if printf '%s\n' "$SPARKLE_PRIVATE_KEY" | .build/artifacts/sparkle/Sparkle/bin/sign_update --ed-key-file - --verify modified.xml >/dev/null; then
    echo "Accepted a modified update feed" >&2
    exit 1
fi
unset SPARKLE_PRIVATE_KEY

# Do not create a tag or draft when signing did not complete.
if env -i PATH="$PATH" REQUIRE_SIGNING=true "$scripts/package.sh" 0.2.0 2>signing-error; then exit 1; fi
grep -q 'Missing signing credentials' signing-error
if "$scripts/publish.sh" 0.2.0 false >/dev/null 2>&1; then exit 1; fi
[[ ! -e calls ]] || exit 1

# A partial upload must leave the release in draft. Resume on the same tag.
if "$scripts/publish.sh" 0.2.0 true >/dev/null 2>&1; then exit 1; fi
[[ "$(cat state)" == true ]] || exit 1
expect_version 0.2.0
touch allow-upload
"$scripts/publish.sh" 0.2.0 true >/dev/null
[[ "$(cat state)" == false ]] || exit 1
"$scripts/publish.sh" 0.2.0 true >/dev/null
[[ "$(grep -c '^release create ' calls)" == 1 ]] || exit 1
[[ "$(grep -c '^release upload ' calls)" == 2 ]] || exit 1
[[ "$(grep -c '^release edit ' calls)" == 1 ]] || exit 1
commit
expect_version 0.2.1
if "$scripts/publish.sh" 0.2.0 true >/dev/null 2>&1; then exit 1; fi
grep -q '^release upload .*appcast-arm64.xml .*appcast-x64.xml' calls
echo "Release checks passed."
