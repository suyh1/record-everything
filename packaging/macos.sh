#!/usr/bin/env bash
set -euo pipefail
app=build/macos/Build/Products/Release/record_everything.app
binary="$app/Contents/MacOS/record_everything"
test "$(lipo -archs "$binary")" = arm64
mkdir -p dist
dmg="dist/record-everything-${VERSION}-macos-arm64.dmg"
stage=$(mktemp -d)
if [[ "$GITHUB_REF_TYPE" == tag ]]; then
  : "${APPLE_CERT_P12:?}" "${APPLE_CERT_PASSWORD:?}" "${APPLE_IDENTITY:?}" "${APPLE_ID:?}" "${APPLE_TEAM_ID:?}" "${APPLE_APP_PASSWORD:?}"
  keychain="$RUNNER_TEMP/distribution.keychain-db"
  pass=$(uuidgen)
  printf '%s' "$APPLE_CERT_P12" | base64 -D > "$RUNNER_TEMP/developer-id.p12"
  security create-keychain -p "$pass" "$keychain"
  security unlock-keychain -p "$pass" "$keychain"
  security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
  security import "$RUNNER_TEMP/developer-id.p12" -k "$keychain" -P "$APPLE_CERT_PASSWORD" -T /usr/bin/codesign
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$keychain"
  while IFS= read -r -d '' item; do
    codesign --force --timestamp --options runtime --sign "$APPLE_IDENTITY" "$item"
  done < <(find "$app/Contents" -depth \( -name '*.dylib' -o -name '*.framework' \) -print0)
  codesign --force --timestamp --options runtime --entitlements macos/Runner/Release.entitlements --sign "$APPLE_IDENTITY" "$app"
fi
codesign --verify --deep --strict "$app"
ditto "$app" "$stage/Record Everything.app"
ln -s /Applications "$stage/Applications"
cp LICENSE "$stage/LICENSE"
hdiutil create -quiet -format UDZO -volname 'Record Everything' -srcfolder "$stage" "$dmg"
if [[ "$GITHUB_REF_TYPE" == tag ]]; then
  codesign --timestamp --sign "$APPLE_IDENTITY" "$dmg"
  xcrun notarytool submit "$dmg" --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" --wait
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
fi
mount=$(mktemp -d)
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$dmg"
trap 'hdiutil detach -quiet "$mount"' EXIT
RECORD_EVERYTHING_SMOKE=1 "$mount/Record Everything.app/Contents/MacOS/record_everything"
