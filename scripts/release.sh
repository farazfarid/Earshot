#!/usr/bin/env bash
# Builds a notarized, stapled DMG: build/Earshot-<version>.dmg
#   VERSION=0.1.0 BUILD_NUMBER=1 scripts/release.sh
# Needs the "Developer ID Application" identity in the keychain and the notarytool profile below
# (xcrun notarytool store-credentials <profile>).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export VERSION="${VERSION:-0.1.0}" BUILD_NUMBER="${BUILD_NUMBER:-1}"
export SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application: FABIAN FARAZ FARID (96J652ZM6T)}"
PROFILE="${NOTARY_PROFILE:-unstuck-notary}"

scripts/build.sh
APP="build/Earshot.app"
codesign --verify --strict --verbose=2 "$APP/Contents/Resources/Earshot.driver"
codesign --verify --deep --strict --verbose=2 "$APP"

STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="build/Earshot-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Earshot $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGE"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"

echo "==> notarizing (takes a few minutes)"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun stapler staple "$APP" >/dev/null 2>&1 || true
spctl --assess --type open --context context:primary-signature -v "$DMG"
shasum -a 256 "$DMG"
echo "ok: $DMG"
