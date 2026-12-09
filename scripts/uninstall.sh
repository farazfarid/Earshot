#!/usr/bin/env bash
# Removes the Earshot driver and app. Settings are kept unless you pass --purge.
set -euo pipefail
HAL="/Library/Audio/Plug-Ins/HAL"
echo "This removes Earshot.driver and /Applications/Earshot.app and restarts coreaudiod"
echo "(all sound stops for about 2 seconds). Your previous output/input becomes the default again."
read -r -p "Continue? [y/N] " ok
[[ "$ok" =~ ^[YyJj]$ ]] || { echo "cancelled"; exit 1; }

pkill -f "Earshot.app/Contents/MacOS/Earshot" 2>/dev/null || true
sudo rm -rf "$HAL/Earshot.driver"
rm -rf "/Applications/Earshot.app"
if [[ "${1:-}" == "--purge" ]]; then
  defaults delete com.farazfarid.Earshot 2>/dev/null || true
  echo "Settings deleted."
fi
sudo killall coreaudiod 2>/dev/null || sudo launchctl kickstart -k system/com.apple.audio.coreaudiod
echo "Earshot removed. Test recordings in ~/Music/Earshot were kept."
