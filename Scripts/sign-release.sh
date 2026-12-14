#!/bin/bash
# Only the release job on an ephemeral GitHub-hosted runner has credentials.
set -euo pipefail
set +x
umask 077
cd "$(dirname "$0")/.."
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] || {
    echo "Requires a GitHub-hosted runner" >&2
    exit 1
}
for key in APPLE_TEAM_ID DEVELOPER_ID_P12 DEVELOPER_ID_PASSWORD APPLE_ID APPLE_APP_PASSWORD VERSION RUNNER_TEMP; do
    if [[ -z "${!key:-}" ]]; then
        echo "::error::Missing $key in macos-release" >&2
        exit 1
    fi
done
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ && "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
app="$PWD/.build/PortFlow.app"
plist="$app/Contents/Info.plist"
[[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" == "$VERSION" ]]
identifier=$(plutil -extract CFBundleIdentifier raw "$plist")
[[ "$identifier" == "io.github.aiShuiJiaoDeXioShou.PortFlow" ]]
codesign --verify --deep --strict "$app"

work=$(mktemp -d "$RUNNER_TEMP/portflow-sign.XXXXXXXX")
keychain="$work/signing.keychain-db"
original=()
while IFS= read -r path; do
    [[ -z "$path" ]] || original+=("$path")
done < <(security list-keychains -d user | sed -E 's/^[[:space:]]*"//;s/"$//')
cleanup() {
    if [[ ${#original[@]} -gt 0 ]]; then security list-keychains -d user -s "${original[@]}" || true; fi
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 7200 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security list-keychains -d user -s "$keychain" "${original[@]}"
printf '%s' "$DEVELOPER_ID_P12" | base64 -D > "$work/identity.p12"
security import "$work/identity.p12" -k "$keychain" -P "$DEVELOPER_ID_PASSWORD" -T /usr/bin/codesign >/dev/null
rm -f "$work/identity.p12"
unset DEVELOPER_ID_P12 DEVELOPER_ID_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
unset password
identity=$(security find-identity -v -p codesigning "$keychain" | awk -v team="($APPLE_TEAM_ID)" '
    /"Developer ID Application: / && index($0,team) && !/CSSMERR/ { print $2 }
')
[[ "$identity" =~ ^[[:xdigit:]]{40}$ ]] || { echo "::error::Expected one valid Developer ID Application for APPLE_TEAM_ID"; exit 1; }

xcrun notarytool store-credentials PortFlow --keychain "$keychain" --apple-id "$APPLE_ID" \
    --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" >/dev/null
unset APPLE_ID APPLE_APP_PASSWORD

notarize() {
    local response="$work/response.json" status result=0
    echo "Submitting $(basename "$2") to Apple for notarization"
    xcrun notarytool submit "$1" --keychain "$keychain" --keychain-profile PortFlow \
        --wait --timeout 2h --output-format json > "$response" || result=$?
    if [[ "$result" == 124 ]]; then
        echo "::error::Timed out waiting for Apple to notarize $(basename "$2"). Apple continues processing. Run Check Apple notarization with run_id=$GITHUB_RUN_ID before retrying."
        exit 124
    elif [[ "$result" != 0 ]]; then
        echo "::error::Notarization failed for $(basename "$2") (exit $result)."
        exit "$result"
    fi
    status=$(plutil -extract status raw "$response")
    echo "Notarization $(plutil -extract id raw "$response"): $status"
    [[ "$status" == Accepted ]] || exit 1
    xcrun stapler staple "$2"
    xcrun stapler validate "$2"
}

sign=(--force --timestamp --keychain "$keychain" --sign "$identity")
cli="$app/Contents/MacOS/portflow"
codesign "${sign[@]}" --options runtime --identifier "$identifier.cli" "$cli"
codesign "${sign[@]}" --options runtime "$app"
for code in "$cli" "$app"; do
    codesign --verify --deep --strict --all-architectures "$code"
    metadata=$(codesign -dv --verbose=4 "$code" 2>&1)
    grep -Fxq "TeamIdentifier=$APPLE_TEAM_ID" <<< "$metadata"
    grep -q '^Authority=Developer ID Application:' <<< "$metadata"
    grep -q '^Timestamp=' <<< "$metadata"
    grep -q '(runtime)' <<< "$metadata"
done
ditto -c -k --keepParent "$app" "$work/submission.zip"
notarize "$work/submission.zip" "$app"
spctl --assess --type execute "$app"
# Both archives include the stapled app. Sign and notarize the outer DMG too.
Scripts/distribute.sh
cd "dist/$VERSION"
name="PortFlow-$VERSION-universal"
codesign "${sign[@]}" --identifier "$identifier.dmg" "$name.dmg"
notarize "$name.dmg" "$name.dmg"
codesign --verify --strict "$name.dmg"
spctl --assess --type open --context context:primary-signature "$name.dmg"
hdiutil verify -quiet "$name.dmg"
shasum -a 256 "$name.dmg" "$name.zip" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
