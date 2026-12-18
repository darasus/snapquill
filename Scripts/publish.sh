#!/bin/bash
# Called only by the release workflow, after both architectures have passed validation.
set -euo pipefail
version="${1:?Missing release version}"
signed="${2:?Missing signing status}"
if [[ "$signed" != true ]]; then
    echo "Only signed and notarized builds can be published." >&2
    exit 1
fi
tag="v$version"
: "${GITHUB_SHA:?}" "${GITHUB_REPOSITORY:?}"
if [[ "$GITHUB_REF" != refs/heads/main || "$(git rev-parse HEAD)" != "$GITHUB_SHA" ]]; then
    echo "Expected the triggering commit on main" >&2
    exit 1
fi
assets=(dist/Snapquill-"$version"-{arm64,x64}.{dmg,zip} dist/appcast-{arm64,x64}.xml dist/SHA256SUMS.txt)
for asset in "${assets[@]}"; do
    [[ -s "$asset" ]] || { echo "Missing release asset: $asset" >&2; exit 1; }
done
(cd dist && shasum -a 256 -c SHA256SUMS.txt)

# Create the ref only after packaging. Never move a tag, even on a retry.
if git show-ref --verify --quiet "refs/tags/$tag"; then
    [[ "$(git rev-list -1 "refs/tags/$tag")" == "$GITHUB_SHA" ]] || {
        echo "$tag belongs to a different commit" >&2; exit 1
    }
else
    gh api "repos/$GITHUB_REPOSITORY/git/refs" -f ref="refs/tags/$tag" -f sha="$GITHUB_SHA" --silent
fi

if draft="$(gh release view "$tag" --json isDraft --jq .isDraft)"; then
    if [[ "$draft" != true ]]; then
        echo "Already published $tag. Leaving the release intact."
        exit 0
    fi
else
    gh release create "$tag" --verify-tag --draft --title "Snapquill $version" --generate-notes \
        --notes "Snapquill 0.1.6 and later can install signed updates in the app. Choose **More (…) → Check for Updates…**, then **Install Update** and **Install and Relaunch**.

**First install or upgrading from 0.1.5 or earlier?** Download the [Apple silicon ZIP](https://github.com/$GITHUB_REPOSITORY/releases/download/$tag/Snapquill-$version-arm64.zip) or [Intel ZIP](https://github.com/$GITHUB_REPOSITORY/releases/download/$tag/Snapquill-$version-x64.zip). Quit Snapquill, unzip the download, and move Snapquill to Applications. This one-time step enables future in-app updates.

Requires macOS 14 or later. Signed with Developer ID and notarized by Apple."
fi

# Retrying a failed upload replaces only draft assets. Publish all downloads together.
gh release upload "$tag" "${assets[@]}" --clobber
gh release edit "$tag" --draft=false --verify-tag
