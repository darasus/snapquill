#!/bin/bash
# Print the version for HEAD. Requires a complete checkout with tags.
set -euo pipefail
floor="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
number='(0|[1-9][0-9]*)'
pattern="^v$number\\.$number\\.$number$"
[[ "v$floor" =~ $pattern ]] || { echo "Invalid version in Info.plist" >&2; exit 1; }
major=${BASH_REMATCH[1]}
minor=${BASH_REMATCH[2]}
patch=${BASH_REMATCH[3]}

# Reuse an existing tag on a retry, even if newer releases have shipped.
tags="$(git tag --points-at HEAD --sort=-v:refname)"
while read -r tag; do
    if [[ "$tag" =~ $pattern ]]; then
        echo "${tag#v}"
        exit 0
    fi
done <<< "$tags"

tags="$(git tag --list --sort=-v:refname)"
while read -r tag; do
    [[ "$tag" =~ $pattern ]] || continue
    a=${BASH_REMATCH[1]}
    b=${BASH_REMATCH[2]}
    c=${BASH_REMATCH[3]}
    if ! git merge-base --is-ancestor "refs/tags/$tag" HEAD; then
        echo "Refusing to release a commit that does not contain $tag" >&2
        exit 1
    fi
    if (( a > major || (a == major && b > minor) || (a == major && b == minor && c >= patch) )); then
        echo "$a.$b.$((c + 1))"
        exit 0
    fi
    break
done <<< "$tags"
echo "$floor"
