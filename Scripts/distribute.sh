#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/.build/PortFlow.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid version: $version" >&2; exit 1; }
out="$PWD/dist/$version"
name="PortFlow-$version-universal"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$out"
codesign --verify --deep --strict "$app"
ditto "$app" "$stage/PortFlow.app"
ln -s /Applications "$stage/Applications"
ditto -c -k --keepParent "$app" "$out/$name.zip"
hdiutil create -quiet -ov -volname "PortFlow $version" -srcfolder "$stage" -fs HFS+ -format UDZO "$out/$name.dmg"
cd "$out"
unzip -tq "$name.zip"
hdiutil verify -quiet "$name.dmg"
shasum -a 256 "$name.dmg" "$name.zip" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
