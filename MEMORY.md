# MEMORY – Earshot (früher Pulse for Mac)

Stand: 2026-12-08 abends (Phase 1 fertig, Phase 2 gebaut + offline getestet, Treiber noch NICHT installiert). Neueste Einträge oben in jedem Abschnitt.

## 2026-12-09 – Phase 3 Vorbereitung (ROG Xbox Ally X)
- Ally per Thunderbolt-Bridge: Mac 10.10.10.2, Ally 10.10.10.3, SSH `fabia@10.10.10.3` (Key, Admin, Firewallregel nur 10.10.10.0/24).
- Windows 10.0.26300 (Insider). Sony „PS Link Driver“ 2.0.322 (eigener Kerneltreiber sony_pslink_drv, Dienst
  sony_pslink_svc), PlayStation PC SDK Runtime 5.50. Headset Pulse Elite = 054C:0ECE hinter dem Adapter.
- USBPcap 1.5.4 (Treiber läuft; silent-Install per winget installierte den Treiber NICHT, interaktiv nötig) + Wireshark 4.6.10.
  Adapter = \\.\USBPcap3, Gerät 4. Mitschnitte nach C:\Users\fabia\earshot-cap\.
- Achtung: USBPcapCMD per Stop-Process beenden kann gepufferte Pakete verlieren → besser tshark mit Autostop.
- Offen: Mitschnitt Einschalten, Tasten, Windows-Lautstärke/Mute.

## 0.1.3 – Screen-Sharing-Mute
- Selbst-Stummschalten auf dem Work-MacBook kam von macOS `screensharingd` (Screen Sharing schaltet den Ausgang des
  ferngesteuerten Macs stumm und erzwingt es binnen ~6 ms erneut). Treiber ignoriert seit Build 3 Mute-Anfragen dieses
  Prozesses auf dem Ausgang (Name per proc_name/sysctl; Fallback: anderer Prozess muted < 150 ms nach Unmute).
  Treiber loggt alle Änderungen: `log show --predicate 'subsystem == "com.farazfarid.earshot"'`. Founder: „klappt perfekt“.
- **1.1.1 (2026-12-10): Guard wieder entfernt** (Treiber 1.0.3, Build 4). Founder: ohne Mute hört er sich und die
  anderen beim Screen Sharing doppelt (Headset + Gegenseite). Screen-Sharing-Mute wird jetzt wieder befolgt; Logging bleibt.
- **1.1.2 (2026-12-10): Guard wieder drin** (Treiber 1.0.4, Build 5). Mit 1.1.1 war das Headset beim Screen Sharing stumm.
  Ursache des Doppel-Tons: Screen Sharing überträgt den Ton zusätzlich an den steuernden Mac. Lösung = Guard behalten und
  den Ton am steuernden Mac (Screen-Sharing-Fenster/Lautstärke) stummschalten. Founder hat das so entschieden.

## 2026-12-09 – Earshot 0.1.0
- Umbenannt (Founder: „denk dir einen besseren Namen“): **Earshot**. Keine Mac-App dieses Namens gefunden; GitHub
  farazfarid/Earshot war frei. Geräte „Earshot“/„Earshot Mic“, UIDs com.farazfarid.earshot.*, Bundle com.farazfarid.Earshot,
  Treiber Earshot.driver (neue Factory-UUID 18241E75-…), Module EarshotCore/CEarshotDSP (Präfix es_), CLI eartool.
- Menüleiste: Kacheln (Mic stumm, Rauschen, Mithören, EQ), Mini-Pegel, Insights (Hörzeit, Ø Pegel, Laut-Anteil >−12 dBFS,
  Sprechzeit, Rauschen entfernt in Pausen, Stimmpegel, 7-Tage-Chart) aus kumulativen Zählern im C-DSP, pro Tag in
  UserDefaults („insights“, 30 Tage). Rechtsklick-Menü, globaler Hotkey ⌥⌘M (Carbon, keine Berechtigung).
- Treiber-Installation aus der App (NSAppleScript „with administrator privileges“, Passwort tippt der Nutzer im macOS-Dialog).
- Notarisierte DMG: build/Earshot-0.1.0.dmg, Apple-Status Accepted, gestapelt. Auf diesem Mac ist Gatekeeper aus
  (spctl „security disabled“) → echter Gatekeeper-Test auf dem Work-MacBook des Founders.
- Landingpage `site/` lokal fertig (EN/DE, Animationen, Impressum/Datenschutz); Deploy erst nach Founder-Test.

## Phase 2 – Stand 2026-12-08
- Gebaut: Treiber (universal, ad-hoc), App „Pulse for Mac.app“ (universal arm64+x86_64, macOS 13), pulsetool.
  `scripts/build.sh` sauber ohne Warnungen. App startet, erkennt Adapter („adapter connected, driver missing“).
- Tests: `scripts/test.sh` → Treiber-Harness alle OK (bitgenauer Loopback, Raten, kubische Lautstärke, Mute,
  Persistenz) + 9 XCTests OK (WAV, Bypass transparent, Limiter, HPF, RNNoise −20 dB+, EQ-Kurven, Balance, Presets).
- Live-Loopback (`pulsetool loopback`, `scripts/test.sh --installed`) erst nach Installation möglich (braucht
  Founder-Passwort). Setzt Lautstärke/Mute der virtuellen Geräte kurz auf 1/aus und stellt sie danach wieder her.
- Grenzen: Kopfhörer-Limiter −0,3 dBFS, Mic-Limiter −1 dBFS. Mic-Latenz Calls-Preset ≈ 31 ms (RNNoise 3×10 ms + Look-ahead).
- Sample-Report (TTS „Anna“ + synthetisches Rauschen, `scripts/make-samples.py`, `docs/samples/REPORT.md`):
  Voice−Pause-SNR roh → Calls → Party: Ventilator 21,4 → 39,8 → 49,7; Tastatur 12,3 → 25,8 → 60,6;
  Leise 26,8 → 46,2 → 54,7 (Stimme −37,9 → −25 dBFS); Zischlaute 45,2 → 63,5 → 65,4;
  Stimmengewirr 17,8 → 16,5 → 14,8 (Kaltstart: Gate kennt die eigene Stimme erst nach dem ersten Sprechen;
  gelernter Pegel wird alle 15 s gespeichert und beim Start gesetzt).
- WAVs liegen lokal in docs/samples, sind per .gitignore NICHT im Repo (macOS-TTS-Stimmen nicht weiterverteilen).
- Snapshot-Modus: `"build/Pulse for Mac.app/Contents/MacOS/PulseForMac" --snapshot <dir>` → PNGs (docs/screenshots).

## Phase 1 – Messung am echten Adapter (2026-12-08, macOS 27.2.1, Apple Silicon)
Rohdaten: `docs/measurements/probe-2026-12-08.txt` (erzeugt mit `Tools/probe.swift`).

- USB: VID 0x054C, PID 0x0ECC, bcdDevice 0x0206, USB 2.0 **Full Speed (12 Mbit/s)**, Klasse 0xEF/02/01 (IAD).
  Seriennummer im UID enthalten (nicht ins Repo schreiben, in Rohdaten geschwärzt).
- Interfaces:
  - IF0 HID „SKY7635x HID Interface“ (2 Endpoints), Vendor-Usage-Pages 0xFF03/0x01 und 0xFF00/0x01,
    Reports bis 271 Byte. Report-IDs: 0xF2/0xF3 (Input/Output/Feature: Feld 0x0A 4 bit 0..15, 0x0B 0..6,
    0x14 12 Byte, 0x15 32 Byte bzw. 256 Byte) → sieht nach Nachrichten-Transport aus (Typ/Subtyp/Header/Payload).
    0xF0 (Feature + Input: 1 Byte 0x50 + 12 Bit), 0xF1 (Feature 256 Byte). Treiber: AppleUserUSBHostHIDDevice.
    Öffnen per IOHIDManager klappt ohne Rückfrage (kein Input-Monitoring-Dialog, Vendor-Page).
  - IF1 Audio Control, IF2/IF3 Audio Streaming (usbaudiod).
  - IF4/IF5 **CDC-ACM** „SKY76302 Bulk Control/Data Interface“ → versteckter serieller Port `cu.usbmodem*`
    (vermutlich Firmware-Update/Steuerung). NICHT öffnen/beschreiben ohne Mitschnitt.
- CoreAudio: **zwei getrennte Geräte**, gleiche ClockDomain, `RelatedDevices` verknüpft:
  - Eingang „PlayStation Link Adapter“ (UID …:2): **1 Kanal, 16-bit Integer**, Raten 8000/11025/16000/22050/24000/32000/44100/**48000** (Standard 48000).
    Latenz 74, Safety Offset 74 Frames. Terminal 'micr'. **Keine** Lautstärke-/Mute-Controls.
  - Ausgang „PlayStation Link Adapter“ (UID …:3): **2 Kanäle, 16-bit Integer**, gleiche Raten, Standard 48000.
    Latenz 50, Safety Offset 50. Terminal 'spkr'. **Keine** Lautstärke-/Mute-Controls (nur ein Boolean-Control
    Klasse 'evis', Wert 0, privat/unbekannt) → darum gehen die Mac-Lautstärketasten am Adapter nicht.
  - Buffer 15–4096 Frames. ModelUID „PlayStation Link Adapter:054C:0ECC“ (zur Erkennung nutzen).
- Konsequenz für Eolyra-Problem: Mic läuft nativ mit **48 kHz** → kein Resampling nötig, wenn der virtuelle
  Mic-Treiber ebenfalls 48 kHz fährt. Maximalrate 48 kHz (88,2/96 kHz gibt es am Adapter nicht).

## Entscheidungen
- Zwei Bridges (wie Eolyra), weil Ein- und Ausgang getrennte CoreAudio-Geräte sind: Ausgangs-Aggregate
  (Adapter-Out = Clock + versteckter Bridge-In mit Drift-Compensation) und Mic-Aggregate (Adapter-In = Clock +
  versteckter Mic-Bridge-Out). Sidetone über lock-freien SPSC-Ring zwischen den beiden IO-Threads.
- Virtuelle Raten: Mic-Paar nur 48000 Hz (RNNoise braucht 48 kHz, Adapter kann 48 kHz nativ);
  Ausgangs-Paar 44100/48000, App stellt den Adapter-Ausgang auf dieselbe Rate.
- IOProcs komplett in C (CPulseDSP), Swift baut nur die Aggregates.
- Rauschunterdrückung: RNNoise (xiph, BSD-3, Modell-Hash 0a8755f8…) als Binär-Blob (3,5 MB, ohne Debug-Floats).
  Apple Voice Processing (AUVoiceProcessingIO) verworfen: braucht eigene Geräte-IO am Standardgerät, macht
  Echo-Cancel/Ducking anderer Apps und lässt sich nicht in den Aggregate-IOProc einhängen.

## Offen
- Installation durch Founder (`scripts/install.sh`, Admin-Passwort, coreaudiod-Neustart) und danach:
  `scripts/test.sh --installed`, Lautstärketasten, Discord-Test, echte A/B-Aufnahme mit dem Pulse Elite.
- Name „Pulse“ ist ein Sony-Produktname → Markenrisiko für Repo/Landingpage/Product Hunt mit Founder klären.
- Developer-ID-Signatur/Notarisierung: nur nach Rückfrage (aktuell ad-hoc).
- Landingpage (`site/`) und Product Hunt: später.
- HID-Tasten/Akku: gelöst über den Bulk-Steuerkanal (siehe Phase 3 und 1.0.0).

## Phase 3 – Protokoll entschlüsselt (2026-12-09)
- Steuerkanal ist NICHT HID, sondern Bulk EP 0x0B/0x8B (vermutlich CDC-Interface 5, auf dem Mac `cu.usbmodem*`), COBS-kodiert.
- Entschlüsselt: Akku (Prop 10, Prozent), Mic-Mute (11), Tasten (12), Lautstärke (14, 0–15), Sidetone (21, 0–15),
  EQ (18: Presets + 5 Bänder −6…+6 als 4-Bit-Nibbles). Details in PROTOCOL.md.
- Mitschnitte in `captures/` (gitignored, enthalten Link-Adressen). Parser: `Tools/usbpcap.py … cobs`.
- USBPcap + Wireshark liegen noch auf dem Ally (für Nachmessungen); später Deinstallation erklären.
- Nächster Schritt: Adapter an den Mac, Kanal nur lesend öffnen (nur Ack-Bytes senden), dann in Earshot einbauen.
- 2026-12-09 Mac-Test (Adapter B 054C:0FA3): Hello allein schaltet den Adapter in "Treiber-Modus" → kein Ton bis Abstecken.
  Earshot darf nie nur Hello senden. Rest des Treiber-Starts (PROTOCOL.md) nötig; Records enthalten die USB-Seriennummer rückwärts.
- 2026-12-09 DURCHBRUCH: Mac spielt den kompletten Windows-Treiber nach (linkprobe mit STARTUP/CONNECT_A/CONNECT_B) → Ton läuft weiter,
  Akku 71 %, Name, EQ gelesen. Offen: 4 "Host-Bytes" im Record (pro Adapter verschieden) – woher? Für andere Nutzer nötig.
- 2026-12-09 Test 3: eigene zufällige Host-Bytes funktionieren genauso → Earshot kann jeden Adapter selbst steuern
  (Adapter-ID = USB-Seriennummer rückwärts, Host-ID selbst erzeugt, Headset-Adresse/Codec aus den Adapter-Meldungen).
  Nächster Schritt: AdapterLink in EarshotCore (Serial-Port, COBS, Zustandsautomat) + UI (Akku, Mute, Sidetone, EQ).

## 1.0.0 – Headset-Steuerung (2026-12-09)
- `AdapterLink` (EarshotCore) öffnet `/dev/cu.usbmodem*` des Adapters (IOKit: VID 054C, PID 0ECC/0FA3), schickt
  Start → Headset annehmen → Audio-Konfiguration, liest alle Werte, Akku jede Minute. `LinkProtocol.swift` = reine Funktionen,
  Test vergleicht Byte für Byte mit Mitschnitt 05. Host-ID: 4 Zufallsbytes, einmal pro Mac in UserDefaults `linkHostID`.
- WICHTIG: Schreibbefehle mit Sender `61` (Treiber). `62` (PS-Link-App) nimmt der Adapter an, das Headset ignoriert ihn
  (braucht den App-Login). Founder hat `61` für Preset/Sidetone/Mute freigegeben, live getestet: alles geht.
- EQ-Preset-Wechsel meldet das Headset nicht zurück → App setzt die Anzeige selbst.
- Mute ist zweiseitig synchron (Headset-Taste ↔ virtuelles Mic ↔ ⌥⌘M).
- Diagnose: `eartool link [sidetone N] [eq N] [mute 0|1] [volume N]` (Earshot vorher beenden, Port ist exklusiv).
- Offen: Adapter A (0ECC) nicht live getestet; Verhalten nach Beenden von Earshot (Adapter bleibt im Treiber-Modus, Abstecken hilft).

## 1.1.0 – Auto-Updater, neues Icon, neue Website (2026-12-09, veröffentlicht)
- Founder 2026-12-09: bleibt Open Source (MIT), kein Bezahlmodell. Repo public: github.com/farazfarid/Earshot,
  Release v1.1.0 mit `Earshot.dmg` (per `scripts/publish.sh`).
- Website live: https://earshot.farazfarid.com – Coolify-App `earshot-site` (UUID in `.coolify-app`), Projekt „LuminaX Websites“,
  öffentliches Repo, Dockerfile in `/site`. Kein Webhook: nach Site-Änderungen Deploy per API anstoßen
  (`ssh root@169.58.117.132` → `POST localhost:8000/api/v1/deploy?uuid=<.coolify-app>`). DNS: Cloudflare A earshot → 169.58.117.132, Proxy an.
- Product Hunt: Launch 1353454 (producthunt.com/posts/earshot-3), live 2026-12-10 00:01 PT, Account fvrvz.
  Website zeigt das Live-Badge (Bild von api.producthunt.com, in CSP freigegeben, Datenschutz Abschnitt 6).
- Cloudflare cacht `/assets/*` 7 Tage: bei jeder CSS/JS-Änderung `?v=N` in index/impressum/datenschutz.html hochzählen.
- Updater: `UpdateCheck.swift` (Core, getestet) + `Updater.swift` (App). Einmal täglich GitHub `releases/latest`, Asset `*.dmg`.
  Installiert nur bei Team-ID 96J652ZM6T, `codesign --verify --deep --strict`, spctl „Notarized Developer ID“, gleicher Bundle-ID
  und Version; nur in /Applications oder ~/Applications; nie während das Mic benutzt wird; danach Neustart.
  End-to-End lokal getestet (0.9.9 → 1.1.0 über `EARSHOT_UPDATE_FEED`), fremd signierte DMG wird abgelehnt.
- Icon: `Packaging/make-icon.swift` Variante „range“ (Punkt + 2 Schallbögen, dunkel). Alternativen: `ring`, `band`.
- Website `site/`: helles warmes Monochrom, Geist lokal, Bento-Raster, echte Screenshots (`Earshot --snapshot <dir> --light`).
