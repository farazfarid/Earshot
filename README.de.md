# Pulse for Mac (Deutsch)

Native macOS-Menüleisten-App mit Audiotreiber für **PlayStation-Link-Funk-Headsets** (Pulse Elite,
Pulse Explore) am PlayStation-Link-USB-Adapter. Lautstärketasten funktionieren, das Mikrofon bekommt
eine Echtzeit-Kette mit Rauschunterdrückung, und du kannst dich selbst hören (Mithören).

> **Nicht mit Sony verbunden.** Pulse for Mac ist ein unabhängiges Open-Source-Projekt und wird von
> Sony Interactive Entertainment weder hergestellt noch unterstützt oder gesponsert.
> PlayStation und Pulse sind Marken ihrer Inhaber.

## Warum
Am Mac erscheint der Adapter als zwei einfache USB-Audiogeräte **ohne Lautstärke- und Stummregler**:
die Lautstärketasten tun nichts, das Mikrofon ist roh und rauscht, Mithören gibt es nicht.
Pulse for Mac setzt zwei virtuelle Geräte vor den Adapter und erledigt das in Software.

## Funktionen
- **Kopfhörer:** Systemlautstärke, Lautstärketasten, Stumm; 10-Band-EQ mit Voreinstellungen und Kurve;
  Crossfeed, Balance, Mono, Limiter
- **Mikrofon** („Pulse for Mac Mic“, 48 kHz): Hochpass → RNNoise → Gate → Auto-Pegel → Kompressor →
  De-Esser → Stimm-EQ → Limiter. Voreinstellungen Party-Chat, Discord/Anrufe, Neutral, Streaming.
  Jede Stufe abschaltbar, Pegelanzeigen, A/B-Vergleich, 8-Sekunden-Testaufnahme
- **Mithören** mit einstellbarem Pegel, direkt oder bearbeitet
- **Mac:** schaltet beim Einstecken automatisch um und beim Abziehen zurück, Start bei Anmeldung,
  Deutsch und Englisch, kein Netzwerkzugriff, keine Telemetrie
- **Noch nicht:** Headset-Tasten und Akkustand (Protokoll unbekannt, siehe [PROTOCOL.md](PROTOCOL.md))

## Installation
macOS 13 oder neuer, Xcode-Befehlszeilenwerkzeuge.

```bash
git clone https://github.com/farazfarid/PulseForMac.git
cd PulseForMac
scripts/install.sh
```

Das Skript baut alles, fragt nach dem Admin-Passwort, kopiert den Treiber nach
`/Library/Audio/Plug-Ins/HAL` und die App nach `/Applications` und startet `coreaudiod` neu
(Ton fällt ca. 2 Sekunden aus). Entfernen: `scripts/uninstall.sh`.

In Discord, Zoom, OBS usw. **Pulse for Mac Mic** als Mikrofon wählen.

## Danksagung
- Treiber- und Brücken-Architektur basiert auf [Eolyra](https://github.com/dinoblack/Eolyra) von dinoblack (MIT)
- Rauschunterdrückung: [RNNoise](https://github.com/xiph/rnnoise) von Xiph.Org / Jean-Marc Valin (BSD-3-Clause)

Lizenz: MIT © 2026 Fabian Faraz Farid. Mehr Details in der [englischen README](README.md).
