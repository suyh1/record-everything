#!/usr/bin/env bash
set -euo pipefail
app=build/macos/Build/Products/Release/record_everything.app
binary="$app/Contents/MacOS/record_everything"
test "$(lipo -archs "$binary")" = arm64
mkdir -p dist
dmg="dist/record-everything-${VERSION}-macos-arm64.dmg"
stage=$(mktemp -d)
codesign --verify --deep --strict "$app"
ditto "$app" "$stage/Record Everything.app"
ln -s /Applications "$stage/Applications"
cp LICENSE "$stage/LICENSE"
hdiutil create -quiet -format UDZO -volname 'Record Everything' -srcfolder "$stage" "$dmg"
mount=$(mktemp -d)
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$dmg"
trap 'hdiutil detach -quiet "$mount"' EXIT
RECORD_EVERYTHING_SMOKE=1 "$mount/Record Everything.app/Contents/MacOS/record_everything"
