#!/usr/bin/env bash
# Builds Earshot.driver (AudioServerPlugIn, universal arm64 + x86_64) into build/drivers/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/drivers/Earshot.driver/Contents"
rm -rf "$ROOT/build/drivers"; mkdir -p "$OUT/MacOS"
clang -bundle -O2 -Wall -Wextra -Werror -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 \
  -fvisibility=hidden -framework CoreAudio -framework CoreFoundation \
  -o "$OUT/MacOS/Earshot" "$ROOT/Driver/EarshotDriver.c"
cp "$ROOT/Driver/Info.plist" "$OUT/Info.plist"
if [[ "${SIGN_IDENTITY:--}" == "-" ]]; then
  codesign --force --sign - "$ROOT/build/drivers/Earshot.driver"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$ROOT/build/drivers/Earshot.driver"
fi
echo "ok: $ROOT/build/drivers/Earshot.driver"
