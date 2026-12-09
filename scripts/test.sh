#!/usr/bin/env bash
# Runs everything that works without installing: driver harness (loads the driver in-process) + DSP unit tests.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
echo "==> driver harness"
[[ -d build/drivers/Earshot.driver ]] || Driver/build-driver.sh
mkdir -p build
clang -O1 -Wall -o build/driver-harness Driver/Tests/harness.c -framework CoreAudio -framework CoreFoundation
build/driver-harness build/drivers/Earshot.driver
echo "==> DSP unit tests"
EARSHOT_RNNOISE_WEIGHTS="$ROOT/Resources/rnnoise-weights.bin" swift test 2>&1 | grep -E "error|Executed|passed|failed" | grep -v "^Test Case.*passed" || true
EARSHOT_RNNOISE_WEIGHTS="$ROOT/Resources/rnnoise-weights.bin" swift test >/dev/null 2>&1 && echo "unit tests OK"
if [[ "${1:-}" == "--installed" ]]; then
  echo "==> live loopback (installed driver)"
  swift build -c release --product eartool >/dev/null
  "$(swift build -c release --show-bin-path)/eartool" loopback
fi
