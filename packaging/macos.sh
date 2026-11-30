#!/usr/bin/env bash
set -euo pipefail
trap 'echo "macOS packaging failed at line $LINENO: $BASH_COMMAND" >&2' ERR
app=build/macos/Build/Products/Release/record_everything.app
binary="$app/Contents/MacOS/record_everything"
test "$(lipo -archs "$binary")" = arm64
mkdir -p dist
dmg="dist/record-everything-${VERSION}-macos-arm64.dmg"
codesign --verify --deep --strict "$app"
temp=$(mktemp -d)
mount="$temp/volume"
mkdir "$mount"
# Reserve room for file-system metadata and extended attributes as the app grows.
app_kib=$(du -sk "$app" | cut -f1)
size_kib=$((app_kib + 65536))
hdiutil create -size "${size_kib}k" -fs HFS+ -type UDRW -volname 'Record Everything' "$temp/staging.dmg"
hdiutil attach -nobrowse -mountpoint "$mount" "$temp/staging.dmg"
trap 'hdiutil detach "$mount" >/dev/null || true' EXIT
ditto "$app" "$mount/Record Everything.app"
ln -s /Applications "$mount/Applications"
cp LICENSE "$mount/LICENSE"
hdiutil detach "$mount"
trap - EXIT
hdiutil convert "$temp/staging.dmg" -format UDZO -o "$dmg"
mkdir -p "$mount"
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$dmg"
trap 'hdiutil detach "$mount" >/dev/null || true' EXIT
codesign --verify --deep --strict "$mount/Record Everything.app"
RECORD_EVERYTHING_SMOKE=1 "$mount/Record Everything.app/Contents/MacOS/record_everything"
