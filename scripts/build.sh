#!/usr/bin/env bash
# Builds "build/Pulse for Mac.app" (universal arm64 + x86_64, macOS 13+), pulsetool and the HAL driver.
# Ad-hoc signed by default. SIGN_IDENTITY="Developer ID Application: …" signs with a real identity.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
VERSION="${VERSION:-0.1.0}"
BUILD="${BUILD_NUMBER:-1}"
SIGN="${SIGN_IDENTITY:--}"

echo "==> driver"
Driver/build-driver.sh

echo "==> swift (universal)"
swift build -c release --arch arm64 --arch x86_64 --product PulseForMac
swift build -c release --arch arm64 --arch x86_64 --product pulsetool
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

APP="$ROOT/build/Pulse for Mac.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/PulseForMac" "$APP/Contents/MacOS/PulseForMac"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Packaging/Info.plist > "$APP/Contents/Info.plist"
cp Packaging/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/rnnoise-weights.bin "$APP/Contents/Resources/"
cp -R Resources/en.lproj Resources/de.lproj "$APP/Contents/Resources/"
cp -R build/drivers/PulseForMac.driver "$APP/Contents/Resources/"   # install.sh can take it from here
mkdir -p build/bin && cp "$BIN/pulsetool" build/bin/pulsetool && cp Resources/rnnoise-weights.bin build/bin/

OPTS=()
[[ "$SIGN" != "-" ]] && OPTS=(--options runtime --timestamp)
codesign --force ${OPTS[@]+"${OPTS[@]}"} --entitlements Packaging/PulseForMac.entitlements --sign "$SIGN" "$APP"
codesign --force --sign "$SIGN" build/bin/pulsetool
codesign --verify --deep --strict "$APP"
lipo -info "$APP/Contents/MacOS/PulseForMac"
echo "ok: $APP"
