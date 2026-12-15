#!/bin/bash
# Provision this repository's release credentials without putting them in shell history.
set -euo pipefail
set +x
umask 077
p12="${1:?Usage: ./Scripts/setup-signing.sh path/to/DeveloperID.p12}"
[[ -f "$p12" ]] || { echo "Certificate export not found." >&2; exit 1; }
p12="$(cd "$(dirname "$p12")" && pwd)/$(basename "$p12")"
[[ -t 0 ]] || { echo "Run this setup in an interactive terminal." >&2; exit 1; }
cd "$(dirname "$0")/.."
repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
if [[ -n "${EXPECTED_REPO:-}" && "$repo" != "$EXPECTED_REPO" ]]; then
    echo "Unexpected repository. No credentials were uploaded." >&2
    exit 1
fi

echo "Snapquill signing setup for $repo"
echo "The certificate and Apple credentials will be stored as GitHub Actions secrets in this repository."
echo "Passwords are hidden while you type."
work="$(mktemp -d)"
keychain="$work/check.keychain-db"
cleanup() {
    security delete-keychain "$keychain" 2>/dev/null || true
    rmdir "$work" 2>/dev/null || true
}
trap cleanup EXIT
security create-keychain -p "$(openssl rand -hex 24)" "$keychain"
while true; do
    read -r -s -p "Export password for $(basename "$p12"): " export_password
    echo
    if security import "$p12" -k "$keychain" -P "$export_password" -T /usr/bin/codesign >/dev/null 2>&1; then
        break
    fi
    echo "Could not open the certificate. Retry or press Control-C to cancel."
done

identity="$(security find-identity -v -p codesigning "$keychain" | awk '/"Developer ID Application:/ { print; exit }')"
team="$(sed -n 's/.*(\([A-Z0-9]\{10\}\))".*/\1/p' <<< "$identity")"
[[ -n "$team" ]] || { echo "Missing Developer ID Application certificate or private key." >&2; exit 1; }
if [[ -n "${EXPECTED_CERT:-}" && "$identity" != *"$EXPECTED_CERT"* ]]; then
    echo "The export does not match the requested signing identity. No credentials uploaded." >&2
    exit 1
fi
echo "Verified Developer ID Application certificate for team $team."
read -r -p "Apple Account email: " apple_id
[[ -n "$apple_id" ]] || exit 1
echo "Use an app-specific password from https://account.apple.com (Sign-In and Security)."
while true; do
    read -r -s -p "App-specific password: " app_password
    echo
    [[ -n "$app_password" ]] || exit 1
    echo "Checking notarization access with Apple..."
    if xcrun notarytool history --apple-id "$apple_id" --password "$app_password" --team-id "$team" >/dev/null; then
        break
    fi
    echo "Notarization check failed. Retry or press Control-C to cancel."
done

echo "Configuring release secrets for $repo..."
printf '%s' "$team" | gh secret set APPLE_TEAM_ID --repo "$repo"
printf '%s' "$apple_id" | gh secret set APPLE_ID --repo "$repo"
printf '%s' "$app_password" | gh secret set APPLE_APP_SPECIFIC_PASSWORD --repo "$repo"
printf '%s' "$export_password" | gh secret set MAC_CSC_KEY_PASSWORD --repo "$repo"
base64 < "$p12" | tr -d '\n' | gh secret set MAC_CSC_LINK --repo "$repo"
echo "Done. Apple signing and notarization are configured for $repo."
