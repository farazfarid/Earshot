#!/usr/bin/env bash
# Installs the Earshot audio driver (needs your admin password) and the app.
#   scripts/install.sh            build if needed, install driver + app, restart coreaudiod
#   scripts/install.sh --no-app   driver only
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_SRC="$ROOT/build/Earshot.app"
DRV_SRC="$ROOT/build/drivers/Earshot.driver"
HAL="/Library/Audio/Plug-Ins/HAL"

if [[ ! -d "$APP_SRC" || ! -d "$DRV_SRC" ]]; then "$ROOT/scripts/build.sh"; fi

echo "Earshot will now:"
echo "  1. copy Earshot.driver to $HAL (admin password)"
[[ "${1:-}" != "--no-app" ]] && echo "  2. copy 'Earshot.app' to /Applications"
echo "  3. restart coreaudiod – all sound stops for about 2 seconds."
read -r -p "Continue? [y/N] " ok
[[ "$ok" =~ ^[YyJj]$ ]] || { echo "cancelled"; exit 1; }

sudo mkdir -p "$HAL"
sudo rm -rf "$HAL/Earshot.driver"
sudo cp -R "$DRV_SRC" "$HAL/"
sudo chown -R root:wheel "$HAL/Earshot.driver"

if [[ "${1:-}" != "--no-app" ]]; then
  pkill -f "Earshot.app/Contents/MacOS/Earshot" 2>/dev/null || true
  rm -rf "/Applications/Earshot.app"
  cp -R "$APP_SRC" "/Applications/"
fi

echo "Restarting coreaudiod …"
sudo killall coreaudiod 2>/dev/null || sudo launchctl kickstart -k system/com.apple.audio.coreaudiod
sleep 3

if system_profiler SPAudioDataType 2>/dev/null | grep -q "Earshot"; then
  echo "Driver loaded: 'Earshot' and 'Earshot Mic' are available."
else
  echo "Driver copied, but the devices are not visible yet. Check: log show --last 2m --predicate 'process == \"coreaudiod\"' | grep -i earshot"
fi
[[ "${1:-}" != "--no-app" ]] && open "/Applications/Earshot.app"
echo "Done. Test the loopback with: scripts/test.sh --installed"
