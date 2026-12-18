#!/bin/bash
# Run after packaging so the signatures cover the final notarized ZIPs.
set -euo pipefail
set +x
: "${SPARKLE_PRIVATE_KEY:?Missing Sparkle signing key}"
version="${1:?Missing release version}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
base="https://github.com/darasus/snapquill/releases"
sign() {
    printf '%s\n' "$SPARKLE_PRIVATE_KEY" | .build/artifacts/sparkle/Sparkle/bin/sign_update --ed-key-file - "$@"
}

for arch in arm64 x64; do
    plist="dist/$arch/Snapquill.app/Contents/Info.plist"
    zip="dist/Snapquill-$version-$arch.zip"
    feed="dist/appcast-$arch.xml"
    [[ "$(plutil -extract CFBundleVersion raw "$plist")" == "$version" ]]
    [[ "$(plutil -extract SUFeedURL raw "$plist")" == "$base/latest/download/appcast-$arch.xml" ]]
    signature="$(sign -p "$zip")"
    swift Scripts/VerifyUpdate.swift "$plist" "$zip" "$signature"
    cat > "$feed" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Snapquill</title>
    <sparkle:bundleIdentifier>org.snapquill.Snapquill</sparkle:bundleIdentifier>
    <item>
      <title>Snapquill $version</title>
      <sparkle:version>$version</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <enclosure url="$base/download/v$version/${zip##*/}" type="application/octet-stream" length="$(stat -f %z "$zip")" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
    sign "$feed"
    sign --verify "$feed"
    xmllint --noout "$feed"
done
(cd dist && shasum -a 256 Snapquill-"$version"-{arm64,x64}.{dmg,zip} appcast-{arm64,x64}.xml > SHA256SUMS.txt)
