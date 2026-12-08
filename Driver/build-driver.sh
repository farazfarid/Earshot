#!/usr/bin/env bash
# Builds PulseForMac.driver (AudioServerPlugIn, universal arm64 + x86_64) into build/drivers/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/drivers/PulseForMac.driver/Contents"
rm -rf "$ROOT/build/drivers"; mkdir -p "$OUT/MacOS"
clang -bundle -O2 -Wall -Wextra -Werror -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
  -fvisibility=hidden -framework CoreAudio -framework CoreFoundation \
  -o "$OUT/MacOS/PulseForMac" "$ROOT/Driver/PulseDriver.c"
cp "$ROOT/Driver/Info.plist" "$OUT/Info.plist"
codesign --force --sign "${SIGN_IDENTITY:--}" "$ROOT/build/drivers/PulseForMac.driver" 2>/dev/null
echo "ok: $ROOT/build/drivers/PulseForMac.driver"
