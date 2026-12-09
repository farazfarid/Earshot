# Earshot (früher „Pulse for Mac“) – Projektregeln für Agenten

Native macOS-Menüleisten-App + AudioServerPlugIn-Treiber für Headsets am PlayStation-Link-USB-Adapter
(Pulse Elite / Pulse Explore, USB 054C:0ECC). Open Source (MIT) unter GitHub `farazfarid/Earshot`. Der lokale Ordner heißt weiter `PulseForMac`.
Landingpage: `site/` (statisch, nginx-Dockerfile) → earshot.farazfarid.com auf Coolify.
Basiert auf Architektur/Code von Eolyra (MIT, github.com/dinoblack/Eolyra), Credit in README + Über-Fenster.

**Lies zuerst `MEMORY.md`** (Messwerte, Entscheidungen, Stand). Halte MEMORY.md am Ende jeder Arbeitsphase aktuell.
USB-Protokoll (Phase 3): `PROTOCOL.md`.

## Aufbau
- `Driver/` – AudioServerPlugIn in C (`EarshotDriver.c`), 2 sichtbare + 2 versteckte virtuelle Geräte.
  `Driver/Tests/harness.c` lädt den Treiber im Prozess (ohne Installation) und prüft Loopback, Lautstärke, Mute, Raten.
- `Sources/CRNNoise/` – RNNoise (BSD-3, xiph), Gewichte als Binär-Blob `Resources/rnnoise-weights.bin`.
- `Sources/CEarshotDSP/` – Echtzeit-DSP in C: Mic-Kette, Kopfhörer-Kette, Sidetone, IOProcs, Meter.
  Regel: im Audio-Thread keine Allokation, keine Locks, kein Objective-C/Swift. Parameter per Seqlock.
- `Sources/EarshotCore/` – Swift: CoreAudio-Helfer, Bridge (private Aggregate Devices), Geräteverwaltung, Einstellungen, HID.
- `Sources/Earshot/` – SwiftUI/AppKit-Menüleisten-App (de + en, `Resources/*.lproj`).
- `Sources/eartool/` – CLI: `process` (WAV durch die Mic-Kette), `presets`, `devices`, `loopback` (installierter Treiber).
- `Tools/` – Messskripte Phase 1 (`probe.swift`, `hidlisten.swift`, `ctl.swift`), laufen mit `swift <datei>`.
- `Packaging/` – Info.plist, Entitlements, Icon (`make-icon.swift`). Die App hat einen versteckten Modus `--snapshot <ordner>` (rendert Popover + alle Tabs als PNG, für Doku/UI-Checks).
- `scripts/` – `build.sh` (universal arm64+x86_64, macOS 13+), `install.sh`, `uninstall.sh`, `make-samples.sh`.
- `site/` – Landingpage (statisch).

## Regeln
- Keine Telemetrie. Einziger Netzwerkzugriff: Update-Prüfung bei GitHub (`UpdateCheck.swift`, vom Founder am 2026-12-09 gewollt).
  Updates nur mit Team-ID 96J652ZM6T + Apple-Notarisierung; Test ohne Push über `EARSHOT_UPDATE_FEED=<release.json>`.
- Name ohne „PlayStation“/„Sony“; README-Hinweis „nicht mit Sony verbunden“.
- Keine Schreibbefehle/Firmware an den Adapter, die nicht exakt aus einem Mitschnitt bekannt sind (PROTOCOL.md).
  HID nur passiv lesen, bis das Protokoll dokumentiert ist.
- Release: `scripts/release.sh` (Developer ID, Notar-Profil `unstuck-notary`, DMG). Founder hat Notarisierung am 2026-12-09 freigegeben.
  Veröffentlichen: `VERSION=x scripts/publish.sh` (Push + GitHub-Release mit `Earshot.dmg`), nur auf Ansage des Founders.
  Jede Release-Version: VERSION/BUILD_NUMBER erhöhen; bei Treiberänderung CFBundleVersion in Driver/Info.plist erhöhen (App bietet dann „Treiber aktualisieren“).
- coreaudiod-Neustart nur mit Ankündigung (Ton fällt kurz aus). Admin-Passwort tippt der Founder selbst.
- Auf dem ROG Ally (Phase 3): nur mitschneiden und Dateien lesen; nichts installieren/ändern ohne Rückfrage.

## Bauen / Testen
```
scripts/build.sh            # build/Earshot.app + build/drivers/Earshot.driver
scripts/test.sh             # Treiber-Harness + DSP-Tests (ohne Installation)
scripts/install.sh          # Admin-Passwort, startet coreaudiod neu (Endnutzer: Button „Treiber installieren“ in der App)
scripts/release.sh          # notarisierte DMG nach build/Earshot-<version>.dmg
```
