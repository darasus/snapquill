#!/bin/bash
# Test version selection and publishing against a temporary Git repository and fake GitHub CLI.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
fixtures="$(mktemp -d)"
trap 'find "$fixtures" -depth -delete' EXIT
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
(cd dist && shasum -a 256 Snapquill-* > SHA256SUMS.txt)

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
echo "Release checks passed."
