#!/usr/bin/env bash
# Removes the Pulse for Mac driver and app. Settings are kept unless you pass --purge.
set -euo pipefail
HAL="/Library/Audio/Plug-Ins/HAL"
echo "This removes PulseForMac.driver and /Applications/Pulse for Mac.app and restarts coreaudiod"
echo "(all sound stops for about 2 seconds). Your previous output/input becomes the default again."
read -r -p "Continue? [y/N] " ok
[[ "$ok" =~ ^[YyJj]$ ]] || { echo "cancelled"; exit 1; }

pkill -f "Pulse for Mac.app/Contents/MacOS/PulseForMac" 2>/dev/null || true
sudo rm -rf "$HAL/PulseForMac.driver"
rm -rf "/Applications/Pulse for Mac.app"
if [[ "${1:-}" == "--purge" ]]; then
  defaults delete com.farazfarid.PulseForMac 2>/dev/null || true
  echo "Settings deleted."
fi
sudo killall coreaudiod 2>/dev/null || sudo launchctl kickstart -k system/com.apple.audio.coreaudiod
echo "Pulse for Mac removed. Test recordings in ~/Music/Pulse for Mac were kept."
