#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Build each slice with the installed SDK. The minimum OS is set in Package.swift.
sdk=$(xcrun --sdk macosx --show-sdk-path)
bins=()
for arch in arm64 x86_64; do
    args=(--build-system native --sdk "$sdk" -c release --arch "$arch" --scratch-path ".build/slices/$arch")
    swift build "${args[@]}"
    bins+=("$(swift build "${args[@]}" --show-bin-path)")
done
app="$PWD/.build/PortFlow.app"
rm -rf "$app" .build/PortFlow.iconset
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/PortFlow.iconset
swiftc -parse-as-library Scripts/Icon.swift -o .build/Icon
.build/Icon
iconutil -c icns .build/PortFlow.iconset -o "$app/Contents/Resources/PortFlow.icns"
cp Scripts/Info.plist "$app/Contents/Info.plist"
cp LICENSE "$app/Contents/Resources/LICENSE"
for tool in PortFlowApp portflow; do
    output="$app/Contents/MacOS/$tool"
    lipo -create "${bins[0]}/$tool" "${bins[1]}/$tool" -output "$output"
    archs=" $(lipo -archs "$output") "
    [[ "$archs" == *" arm64 "* && "$archs" == *" x86_64 "* ]] || { echo "Missing slice: $tool ($archs)" >&2; exit 1; }
    # A legacy linked SDK opts out of the system's modern window appearance.
    xcrun vtool -show-build "$output" | awk '
        $1 == "sdk" { count++; if ($2 + 0 < 26) bad = 1 }
        END { exit (count != 2 || bad) }
    ' || { echo "Both $tool slices must link against macOS SDK 26 or newer" >&2; exit 1; }
    strip -x "$output"
done
identifier=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
codesign --force --sign - --identifier "$identifier.cli" "$app/Contents/MacOS/portflow"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
