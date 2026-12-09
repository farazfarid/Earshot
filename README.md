
<p align="center"><img src="site/assets/img/icon.png" width="96" alt=""></p>

# Earshot

<p align="center">
  <img src="docs/screenshots/popover.png" width="320" alt="Earshot quick settings in the menu bar">
  <img src="docs/screenshots/popover-insights.png" width="320" alt="Earshot insights">
</p>

**[Download the notarized DMG](https://github.com/farazfarid/Earshot/releases/latest/download/Earshot.dmg)** · [earshot.farazfarid.com](https://earshot.farazfarid.com)

A native macOS menu bar app and audio driver for **PlayStation Link wireless headsets** (Pulse Elite,
Pulse Explore) on the PlayStation Link USB adapter. Volume keys work, the mic gets a real-time
processing chain with noise suppression, and you can hear yourself (sidetone).

> **Not affiliated with Sony.** Earshot is an independent open-source project. It is not made,
> endorsed or sponsored by Sony Interactive Entertainment. PlayStation and Pulse are trademarks of their owners.
> *(Deutsch: [README.de.md](README.de.md) – nicht mit Sony verbunden.)*

## Why
On a Mac the adapter shows up as two plain USB audio devices with **no volume or mute controls**: the
volume keys do nothing, the mic is raw and noisy, and there is no sidetone. Earshot puts two virtual
devices in front of the adapter and does the work in software.

## Features
**Headphones**
- System volume, volume keys and mute (virtual device "Earshot", cubic volume curve)
- 10-band EQ with presets (Flat, Bass Boost, FPS, Music, Movies, Voice clarity, Treble, Night) and a live curve
- Crossfeed, balance, mono, look-ahead limiter (−0.3 dBFS)

**Microphone** (virtual device "Earshot Mic", 48 kHz, no resampling)
- High-pass → RNNoise noise suppression → gate/expander → auto level (AGC) → compressor → de-esser → voice EQ → limiter
- Presets: Party Chat, Discord/Calls, Neutral, Streaming. Every stage can be switched off.
- Own-voice tracking so the gate and AGC ignore people talking in the background
- Live meters, A/B switch (raw vs. processed), 8-second test recording saved as A/B WAV pair
- Real-time safe: no allocation, no locks, no Swift in the audio thread; parameters via seqlock

**Sidetone** – hear your own voice, direct (lowest delay) or processed, adjustable level

**Menu bar**
- Quick settings: mic mute, noise suppression, sidetone, EQ; live mic level
- Insights: listening time, average and loud level, talk time, noise removed, your voice level, 7-day chart (stored only on your Mac)
- Right-click menu with presets; ⌥⌘M mutes the mic in every app

**Mac integration**
- Switches the system output/input to the headset when the adapter is plugged in, restores the previous devices when unplugged
- Launch at login, settings remembered, German and English
- Rebuilds the audio path after sleep/wake
- Updates itself from GitHub releases: once a day it checks the latest release, verifies the Developer ID
  team and Apple notarization, swaps the app and relaunches (never while the mic is in use; can be switched off)
- No telemetry: the update check is the only network request

**Headset control** (through the adapter's control channel, protocol in [PROTOCOL.md](PROTOCOL.md))
- Battery level in the menu bar
- Hardware mic mute, in sync with the headset's mute button and ⌥⌘M
- Headset volume and the headset's own zero-latency sidetone
- Headset EQ: Standard, Bass Boost, Shooter and the three Audio Modes, with a 5-band editor (−6…+6 dB)
  for the Audio Modes. The EQ is stored in the headset and works on every device.

## Mic quality
Measured with synthetic scenes (TTS voice + noise) through the real C chain. Voice − pause = audible SNR, higher is better:

| Scene | Raw | Discord/Calls | Party Chat |
|---|---:|---:|---:|
| Fan noise | 21.4 dB | 39.8 dB | 49.7 dB |
| Keyboard | 12.3 dB | 25.8 dB | 60.6 dB |
| Quiet speaker | 26.8 dB (voice −37.9 dBFS) | 46.2 dB (voice −25 dBFS) | 54.7 dB |
| Sibilants | 45.2 dB | 63.5 dB | 65.4 dB |
| Background voices | 17.8 dB | 16.5 dB | 14.8 dB |

Background voices are hard for any single-mic suppressor; the gate improves once it has heard your voice.
Details: [docs/samples/REPORT.md](docs/samples/REPORT.md). Make your own A/B recording in Settings → Microphone.

## Install
1. Download [Earshot.dmg](https://github.com/farazfarid/Earshot/releases/latest/download/Earshot.dmg) (notarized by Apple), drag Earshot into Applications and open it.
2. Click **Install driver** in the menu bar and enter your Mac password in the macOS dialog. The audio service restarts (sound stops for about 2 seconds).

Requirements: macOS 13 or later, Apple Silicon or Intel, admin rights for the driver.
Remove: Settings → General → Remove driver, then drag the app to the Trash.

From source: `scripts/install.sh` builds everything and installs driver + app (ad-hoc signed).

## Use
1. Plug in the adapter and turn on the headset.
2. Earshot sets "Earshot" as output and "Earshot Mic" as input (or click *Use as default*).
3. In Discord, Zoom, OBS and so on, pick **Earshot Mic** as the microphone.
4. Volume keys now control the headset.

## Develop
```bash
scripts/build.sh     # build/Earshot.app (universal) + driver + eartool
scripts/release.sh   # Developer ID signing, DMG, notarization (maintainer)
scripts/publish.sh   # push + GitHub release with Earshot.dmg (maintainer, after release.sh)
scripts/test.sh      # driver harness (loads the driver in-process) + DSP unit tests
scripts/test.sh --installed   # adds a live loopback test against the installed driver
build/bin/eartool process in.wav out.wav --preset calls   # run a WAV through the mic chain
```

| Path | What |
|---|---|
| `Driver/` | AudioServerPlugIn (C): 2 visible + 2 hidden loopback devices |
| `Sources/CEarshotDSP/` | real-time DSP and IOProcs (C) |
| `Sources/CRNNoise/` | RNNoise (BSD-3) |
| `Sources/EarshotCore/` | CoreAudio helpers, aggregate bridges, device management, settings, HID |
| `Sources/Earshot/` | SwiftUI/AppKit menu bar app |
| `Sources/eartool/` | command line tool |

How it works: the app builds two private aggregate devices. In each, the real adapter is the clock
master and a hidden half of a virtual loopback pair is drift-corrected against it. A C IOProc moves the
audio between them and runs the DSP. The adapter's output and input are separate CoreAudio devices,
so there are two bridges; sidetone crosses between them through a lock-free ring.

## Credits
- Driver and bridge architecture based on [Eolyra](https://github.com/dinoblack/Eolyra) by dinoblack (MIT)
- Noise suppression: [RNNoise](https://github.com/xiph/rnnoise) by Xiph.Org / Jean-Marc Valin (BSD-3-Clause)

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## License
MIT © 2026 Fabian Faraz Farid
