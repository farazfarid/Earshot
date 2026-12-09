# Adapter protocol notes (USB 054C:0ECC)

Status: **two captures decoded (2026-12-09): driver session + PS Link app.** Source: USBPcap on a ROG Xbox Ally X running the official
Windows driver (PS Link Driver 2.0.322), headset PULSE Elite. Capture `captures/02-session.pcap`
(local only, not in git: it contains the headset's and adapter's link addresses). Parser: `Tools/usbpcap.py`.

Rule stays: Earshot only ever sends byte sequences that appear **exactly** in a capture. Everything marked
*(guess)* is interpretation and must not drive a write.

## Interfaces (from macOS, Phase 1)
| IF | Class | Use on Windows |
|---|---|---|
| 0 | HID (vendor pages 0xFF03, 0xFF00) | **not used at all** by the Windows driver (no interrupt traffic) |
| 1 | Audio Control | – |
| 2 | Audio Streaming, mic, EP 0x8C iso in | `SET_INTERFACE alt 1` + `SET_CUR` 48000 Hz when a recording app opens |
| 3 | Audio Streaming, headphones, EP 0x0C iso out | same, 48000 Hz |
| 4 / 5 | CDC-ACM "SKY76302 Bulk Control/Data" | **control channel**: bulk EP 0x0B (host→adapter) and 0x8B (adapter→host) |

That EP 0x0B/0x8B belong to IF 5 is a *(guess)* from the descriptor layout: the capture started after
enumeration, so it has no descriptors. Verify on the Mac (ioreg / IOUSBHost) before writing code.
On macOS IF 4/5 shows up as a hidden `cu.usbmodem*` port, so the channel may be usable from user space.

No vendor control transfers were seen. The only control transfers are standard UAC ones:
`00 0b 01 00 0[23] 00 00 00` (SET_INTERFACE alt 1) and `22 01 00 01 [0c|8c] 00 03 00 80 bb 00` (sample rate 48000).

## Framing (bulk)
Every message ends in `00`. The second byte is the class:

| Class | Meaning |
|---|---|
| `10` | link / adapter status |
| `20` | property traffic (read, write, notify) |
| `30` | acknowledgement |

The first byte varies (`01`…`09`, `23`); its meaning is unknown *(sequence or channel)*.

### Acknowledgements the host sends (seen exactly)
| After the adapter sends | Host replies |
|---|---|
| `07 10 01 …` (status, 59 bytes) | `03 10 01 01 00` |
| `09 18 82 03 …` (72 bytes, on connect) | `03 10 03 01 00` |
| `05 10 08 10 02 00` | `03 10 08 01 00` |
| `05 10 06 08 10 00` (headset off) | `03 10 06 01 00` |
| any `xx 20 20 88 23 …` notification | `03 30 01 00` |

The adapter repeats the 59-byte status about every 0.3–1.5 s until it gets `03 10 01 01 00`.

### Property messages (headset settings, via the adapter)
| Direction | Bytes | Meaning |
|---|---|---|
| host → | `03 20 61 01 02 52 <tag> fe <n> <prop> fe <args…> 00` | read property, `<n>` = byte count after it |
| host → | `03 20 61 01 06 52 <prop> fe <len> <value…> 00` | write property |
| ← adapter | `06 30 01 04 20 20 01 00` | request accepted |
| ← adapter | `xx 20 20 88 23 <prop> fe <len> <data…> 00` | value (reply **or** unsolicited change from the headset) |

## Properties seen
| Prop | Value(s) seen | Meaning |
|---|---|---|
| `01` | 30-byte record with both link addresses | paired device record |
| `02`, `03` | `0c "PULSE Elite" 01` | headset name |
| `05` | `"en-US"` | language |
| `10` | `48 01 01` | **battery**: first byte = percent (`0x48` = 72 %, app showed 73 % a few minutes later). Bytes 2–3 *(guess: charging state)* |
| `11` | `04` → `05` (mute on) → `04` (mute off) | **mic mute from the headset button** (`05` = muted) |
| `12` | 4 bytes, first byte `02`/`04` then `01` | button / prompt event *(guess: `02` vol, `04` mute, `01` = released or prompt ended)* |
| `14` | `05` at connect, `05`/`04` after vol up/down on the headset; host wrote `04`…`0e` | **headphone volume** in steps. Windows slider below 20 % → 20 % ended at `0a`, 20 % → 80 % ended at `0e`, so the mapping is not linear *(guess: 0…15 on a dB curve, matches HID usage 0x0A 0…15)* |
| `16` | `0f` → `01` (mute on) → `0f` | changes together with `11` *(mic level?)* |
| `18` | see “EQ” below | EQ presets and custom curves |
| `1a` | `01` | unknown |
| `21` | `01`…`0f` | **sidetone level** (app slider; min seen `01`, max `0f`) |

### Writes from the PS Link app (capture `03-app.pcap`)
The app uses `03 20 62 01 …` (the driver uses `61`), otherwise the same format. The byte before `52` is
`06` for “set value” and `05` when a slider lands on its lowest step or mic mute is switched off
*(guess: `05` = off/minimum, its value byte is then ignored)*. Exact sequences seen:

| Action | Bytes host → adapter |
|---|---|
| mic mute on | `03 20 62 01 06 52 11 fe 01 01 00` → headset notifies `16 = 01`, `11 = 05` |
| mic mute off | `03 20 62 01 05 52 11 fe 01 01 00` → `16 = 0f`, `11 = 04` |
| sidetone = n (1…15) | `03 20 62 01 06 52 21 fe 01 <n> 00` |
| sidetone lowest | `03 20 62 01 05 52 21 fe 01 01 00` |
| volume = n | `03 20 62 01 06 52 14 fe 01 <n> 00` |
| volume lowest | `03 20 62 01 05 52 14 fe 01 01 00` |
| select EQ preset | `03 20 62 01 05 52 18 fe 02 <bank> <idx> 00` |
| edit custom EQ | `03 20 62 01 0[89] 52 18 fe 05 01 <idx> <a> <b> 01 00` |

The adapter answers every write with `06 30 01 04 40 20 01 00` and then notifies the new value.

### EQ (prop 18)
Presets are addressed as (bank, index): `01 01` = Standard (flat), `02 01` Bass Boost, `02 02` Shooter,
`02 03`…`02 05` Audio Mode 1–3 (user-editable). Names come from reads `fe 05 18 fe 02 02 <idx>`.
Gains are read with `fe 04 18 fe 01 <idx>` and come back as `01 <idx> <a> <b> 01`:
Standard `01 01`, Bass Boost `0f 32`, Audio Mode 1 `01 01` (flat).
Editing Audio Mode 1: lowest band to max → `<a> <b>` = `06 01`, then a middle band to min → `06 0a`.
How the bands pack into `<a> <b>` is **not decoded yet**: needs a capture that moves every band.

### Not available on the PULSE Elite
Game/Chat balance (the app shows it only for other devices). Mic boom and the PS Link button send nothing.
The app also offers firmware updates: Earshot will never do that.

## What Windows does with each user action (timestamps in the capture)
| t (s) | Action | Traffic |
|---|---|---|
| 0–3.4 | headset off | adapter repeats status, host acks |
| 3.8–6.7 | headset switched on | connect handshake, host reads props 10, 05, 03, 02, 18 (EQ table), 14, 21, 1a, 16, 11, then writes `14 = 04` |
| 25.6 | headset vol + | notify `12 = 02…`, `14 = 05` |
| 33.2 | headset vol − | notify `12 = 01…`, `14 = 04` |
| 42.5 | headset mic mute on | notify `12 = 04…`, `16 = 01`, `11 = 05` |
| 50.7 | headset mic mute off | notify `12 = 04…`, `16 = 0f`, `11 = 04` |
| 111.3, 120.0 | Windows volume slider | host writes `14` in steps (`05`…`0a`, then `0b`…`0e`), headset echoes |
| ~60–100 | mic boom, PS Link button on the headset (both done) | **no bulk traffic**: handled inside headset/adapter |
| 141.5 | mic opened in Windows settings | only the UAC stream start, **no** bulk message |
| – | Windows mic mute | **no traffic**: Windows mutes locally |
| 166.9 | headset off | `05 10 06 08 10 00`, host acks |

## Next steps
1. Confirm on the Mac which interface owns EP 0x0B/0x8B; open it read-only and check that notifications
   arrive (they may need the host acks, which are exact bytes from the capture).
2. EQ: capture moving each band of Audio Mode 1 one step at a time to decode `<a> <b>`.
3. Earshot: battery (10), mic mute (11), volume (14), sidetone (21), EQ preset (18) – read first,
   then the exact writes above.
