#!/usr/bin/env bash
# Publishes a finished release on GitHub (farazfarid/Earshot): pushes main and the tag, creates the release
# with the notarized DMG as "Earshot.dmg" (the website links releases/latest/download/Earshot.dmg and the
# in-app updater looks for the .dmg asset of the latest release).
#   VERSION=1.1.0 scripts/publish.sh [notes.md]
# Run scripts/release.sh first. Nothing here runs automatically.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:?set VERSION, e.g. VERSION=1.1.0}"
DMG="build/Earshot-$VERSION.dmg"
[[ -f "$DMG" ]] || { echo "missing $DMG – run scripts/release.sh first"; exit 1; }
xcrun stapler validate "$DMG" >/dev/null || { echo "$DMG is not notarized/stapled"; exit 1; }
VOL=$(mktemp -d); hdiutil attach "$DMG" -nobrowse -readonly -mountpoint "$VOL" >/dev/null
V=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$VOL/Earshot.app/Contents/Info.plist"); hdiutil detach "$VOL" >/dev/null
[[ "$V" == "$VERSION" ]] || { echo "DMG contains $V, not $VERSION"; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "commit your changes first"; exit 1; }

NOTES="${1:-}"
cp "$DMG" build/Earshot.dmg
git tag -a "v$VERSION" -m "Earshot $VERSION" 2>/dev/null || true
if ! git remote get-url origin >/dev/null 2>&1; then
  # First publish: create the public repo and link it.
  gh repo create farazfarid/Earshot --public --description "PlayStation Link headsets (Pulse Elite / Explore) on the Mac: driver, menu bar app, headset control" --source . --remote origin
fi
git push origin main "v$VERSION"
if [[ -n "$NOTES" ]]; then
  gh release create "v$VERSION" build/Earshot.dmg --repo farazfarid/Earshot --title "Earshot $VERSION" --notes-file "$NOTES"
else
  gh release create "v$VERSION" build/Earshot.dmg --repo farazfarid/Earshot --title "Earshot $VERSION" --generate-notes
fi
echo "published v$VERSION: https://github.com/farazfarid/Earshot/releases/tag/v$VERSION"
