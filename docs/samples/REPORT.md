# Mic chain – before/after

Synthetic test: German TTS voice (macOS `say`, Anna) + synthesized noise, 48 kHz mono, 24-bit.
Processed by the real C chain (`pulsetool process`), latency-compensated.
Voice = RMS while the clean voice is active, Pause = RMS where the voice is silent (lower = less noise).
Voice − pause is the audible signal-to-noise ratio; higher is better.

| Scene | Version | Voice dBFS | Pause dBFS | Voice − pause | Peak dBFS |
|---|---|---:|---:|---:|---:|
| 1-ventilator | vorher (roh) | -21.8 | -43.2 | 21.4 dB | -6.1 |
| 1-ventilator | nachher (calls) | -22.8 | -62.6 | 39.8 dB | -6.8 |
| 1-ventilator | nachher (party) | -23.3 | -73.0 | 49.7 dB | -4.8 |
| 2-tastatur | vorher (roh) | -21.6 | -33.9 | 12.3 dB | 0.3 |
| 2-tastatur | nachher (calls) | -22.7 | -48.6 | 25.8 dB | -6.8 |
| 2-tastatur | nachher (party) | -23.3 | -83.9 | 60.6 dB | -4.6 |
| 3-leise-sprecher | vorher (roh) | -37.9 | -64.7 | 26.8 dB | -22.0 |
| 3-leise-sprecher | nachher (calls) | -25.1 | -71.3 | 46.2 dB | -8.6 |
| 3-leise-sprecher | nachher (party) | -25.1 | -79.8 | 54.7 dB | -7.8 |
| 4-zischlaute | vorher (roh) | -19.9 | -65.1 | 45.2 dB | -4.3 |
| 4-zischlaute | nachher (calls) | -23.2 | -86.6 | 63.5 dB | -8.3 |
| 4-zischlaute | nachher (party) | -23.8 | -89.2 | 65.4 dB | -8.4 |
| 5-stimmengewirr | vorher (roh) | -21.8 | -39.6 | 17.8 dB | -6.0 |
| 5-stimmengewirr | nachher (calls) | -22.7 | -39.2 | 16.5 dB | -5.9 |
| 5-stimmengewirr | nachher (party) | -23.2 | -38.0 | 14.8 dB | -4.9 |
