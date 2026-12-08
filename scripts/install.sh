#!/usr/bin/env bash
# Installs the Pulse for Mac audio driver (needs your admin password) and the app.
#   scripts/install.sh            build if needed, install driver + app, restart coreaudiod
#   scripts/install.sh --no-app   driver only
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_SRC="$ROOT/build/Pulse for Mac.app"
DRV_SRC="$ROOT/build/drivers/PulseForMac.driver"
HAL="/Library/Audio/Plug-Ins/HAL"

if [[ ! -d "$APP_SRC" || ! -d "$DRV_SRC" ]]; then "$ROOT/scripts/build.sh"; fi

echo "Pulse for Mac will now:"
echo "  1. copy PulseForMac.driver to $HAL (admin password)"
[[ "${1:-}" != "--no-app" ]] && echo "  2. copy 'Pulse for Mac.app' to /Applications"
echo "  3. restart coreaudiod – all sound stops for about 2 seconds."
read -r -p "Continue? [y/N] " ok
[[ "$ok" =~ ^[YyJj]$ ]] || { echo "cancelled"; exit 1; }

sudo mkdir -p "$HAL"
sudo rm -rf "$HAL/PulseForMac.driver"
sudo cp -R "$DRV_SRC" "$HAL/"
sudo chown -R root:wheel "$HAL/PulseForMac.driver"

if [[ "${1:-}" != "--no-app" ]]; then
  pkill -f "Pulse for Mac.app/Contents/MacOS/PulseForMac" 2>/dev/null || true
  rm -rf "/Applications/Pulse for Mac.app"
  cp -R "$APP_SRC" "/Applications/"
fi

echo "Restarting coreaudiod …"
sudo killall coreaudiod 2>/dev/null || sudo launchctl kickstart -k system/com.apple.audio.coreaudiod
sleep 3

if system_profiler SPAudioDataType 2>/dev/null | grep -q "Pulse for Mac"; then
  echo "Driver loaded: 'Pulse for Mac' and 'Pulse for Mac Mic' are available."
else
  echo "Driver copied, but the devices are not visible yet. Check: log show --last 2m --predicate 'process == \"coreaudiod\"' | grep -i pulse"
fi
[[ "${1:-}" != "--no-app" ]] && open "/Applications/Pulse for Mac.app"
echo "Done. Test the loopback with: scripts/test.sh --installed"
