# Adapter protocol notes (USB 054C:0ECC)

Status: **decoded from three captures (2026-12-09).** Source: USBPcap on a ROG Xbox Ally X with the official
Windows driver (PS Link Driver 2.0.322) and the PS Link app, headset PULSE Elite.
Captures (local only, not in git, they contain the devices' link addresses):
`02-session.pcap` (driver: connect, headset buttons, Windows volume), `03-app.pcap` (app: EQ preset,
sidetone, mic mute, volume), `04-eq.pcap` (app: every EQ band to +6 / −6 / 0).
Parser: `python3 Tools/usbpcap.py <file> [dump|cobs]`.

Rule stays: Earshot only ever sends messages that appear **exactly** in a capture (or differ only in a
value byte whose meaning is proven below). Firmware update traffic is never sent.

## Transport
| IF | Class | Use on Windows |
|---|---|---|
| 0 | HID (vendor pages 0xFF03, 0xFF00) | **not used** by the Windows driver |
| 2 | Audio Streaming, mic, EP 0x8C iso in | 48 kHz |
| 3 | Audio Streaming, headphones, EP 0x0C iso out | 48 kHz |
| 4 / 5 | CDC-ACM "SKY76302 Bulk Control/Data" | **control channel**: bulk EP 0x0B (host→adapter), 0x8B (adapter→host) |

That EP 0x0B/0x8B belong to IF 5 is a *(guess)* from the descriptor layout (the captures have no
descriptors). On macOS IF 4/5 appears as a hidden `cu.usbmodem*` port, so the channel is probably usable
from user space as a serial port or via IOUSBHost. Verify before writing code.

Only standard UAC control transfers were seen (SET_INTERFACE, sample rate 48000). No vendor requests.

## Framing
Every bulk message is **COBS-encoded and terminated by `00`**. All bytes below are *decoded*.
The first decoded byte is the class:

| Class | Meaning |
|---|---|
| `10` | link / adapter status |
| `20` | property message |
| `30` | acknowledgement |
| `00`, `18` | pairing records, connect info (not needed for Earshot) |

## Link status and acks
| Adapter sends | Host replies | Meaning |
|---|---|---|
| `10 01 <link record, name "PULSE Elite">` | `10 01 00` | status, repeated every 0.3–1.5 s until acked |
| `18 82 03 …` (on connect) | `10 03 00` | headset connected |
| `10 08 10 02` | `10 08 00` | – |
| `10 06 08 10` | `10 06 00` | headset switched off |
| any `20 20 …` property message | `30 01` | ack |

## Property messages
| Direction | Decoded bytes |
|---|---|
| host → write | `20 6x 00 00 52 <prop> fe <len> <data…>` |
| host → read | `20 6x 00 00 52 00 fe <n> <prop> fe <args…>` |
| ← accepted | `30 01 04 x0 20 00` |
| ← value | `20 20 yy 23 <prop> fe <len> <data…>` (reply to a read, echo of a write, or a change on the headset) |

`x` = `1` from the driver, `2` from the app (`yy` = `88` / `90` accordingly). Either works as sender id
*(guess: Earshot uses `61`, like the driver)*.

## Properties
| Prop | Data | Meaning |
|---|---|---|
| `01` | link record | paired devices |
| `02`, `03` | `00 "PULSE Elite" 00` | headset name |
| `05` | `"en-US"` | language |
| `10` | `48 00 00` | **battery**: byte 0 = percent (`0x48` = 72 %; app showed 73 % minutes later). Bytes 1–2 *(guess: charging flags)* |
| `11` | notify `04` / `05`; write `01` / `00` | **mic mute**. Write `01` = mute, `00` = unmute. Headset reports `05` muted, `04` unmuted *(bit 0 = mute)* |
| `12` | `<btn> 00 00 00` | **button event**: `02` vol +, `01` vol −, `04` mic mute button, `00` released |
| `14` | `00`…`0f` | **headphone volume**, 16 steps. Windows slider < 20 % → 20 % gave `0a`, 80 % gave `0e` (Windows uses a curve) |
| `16` | `0f` / `00` | follows mic mute *(mic level)* |
| `18` | see EQ | EQ |
| `1a` | `00` | unknown |
| `21` | `00`…`0f` | **sidetone** level |

### EQ (prop 18)
Five bands (Bass, Low, Mid, High, Treble), each −6…+6 dB, as **signed 4-bit values**, packed into 3 bytes:

```
byte0 = Bass | Low << 4      byte1 = Mid | High << 4      byte2 = Treble
```
(`06` = +6, `0a` = −6, `f` = −1). Example: Bass Boost = `23 00 00` (Bass +3, Low +2),
Shooter = `0f 32 00` (Bass −1, Low 0, Mid +2, High +3).

| Sub | Read args | Reply / write data | Meaning |
|---|---|---|---|
| `00` | `18 fe 01 00` | `00 <idx>` | selected preset |
| `01` | `18 fe 02 01 <idx>` | `01 <idx> <b0> <b1> <b2>` | gains of a preset |
| `02` | `18 fe 02 02 <idx>` | `02 <idx> 00 <name> 00` | name of a preset |

Presets: `00` Standard (flat), `01` Bass Boost, `02` Shooter, `03`–`05` Audio Mode 1–3 (user-editable).

Exact writes seen:
| Action | Decoded write |
|---|---|
| select preset | `20 62 00 00 52 18 fe 02 00 <idx>` |
| set gains of Audio Mode 1 | `20 61 00 00 52 18 fe 05 01 03 <b0> <b1> <b2>` |
| mic mute on / off | `20 62 00 00 52 11 fe 01 01` / `… 01 00` |
| sidetone | `20 62 00 00 52 21 fe 01 <0…0f>` |
| volume | `20 62 00 00 52 14 fe 01 <0…0f>` |

## What Windows does
- **On connect** it reads props 00, 01, 10, 05, 03, 02, the EQ table, 14, 21, 1a, 16, 11, then writes volume.
- **Headset buttons** (volume, mic mute) arrive as prop 12 plus the new value of 14 or 11.
- **Windows mic mute** sends nothing: Windows mutes locally.
- **Mic boom and the PS Link button** send nothing.
- **Game/Chat balance** is not offered for the PULSE Elite.

## Next steps
1. On the Mac: find which interface owns EP 0x0B/0x8B, open it, read only, and send only the acks.
   Check that status and property messages arrive.
2. Earshot read-only: battery (10), mic mute (11), volume (14), sidetone (21), EQ (18).
3. Then the exact writes above: mic mute, sidetone, volume sync, EQ preset, custom EQ.
