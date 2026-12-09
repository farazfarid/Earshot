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

EP 0x0B/0x8B belong to **IF 5** (confirmed from the configuration descriptor in `05-adapterB-hub3.pcap`).
On macOS IF 4/5 is claimed by AppleUSBACM and appears as `/dev/cu.usbmodem*`.

### Two adapter models
| PID | Sony name (firmware folder) | Seen on |
|---|---|---|
| `0ECC` | AdapterA | ROG Ally (captures 02–04) |
| `0FA3` | Encryption_AdapterB | personal Mac, capture 05 |

Both speak the same protocol; headset property traffic is **plaintext on both**.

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

## Startup (capture 05, adapter plugged in)
The adapter stays silent until the host sends **hello**. Raw → decoded:

| Raw (as sent) | Decoded | Meaning |
|---|---|---|
| `01 02 01 00` → | `00 01` | hello |
| ← `01 02 01 01 00` | `00 01 00` | hello ack |
| ← `02 10 01 00` | `10 00` | link status (no headset) |
| `02 10 01 01 00` → | `10 00 00` | ack |

Afterwards the driver sets a few adapter options (class `00`, adapter properties in group `f0`, e.g. `0c f0`
link state, `0a f0` link record). None of these are needed for reading headset properties *(to verify on Mac)*.

### macOS test 2026-12-09 (adapter B, `Tools/linkprobe.py`)
- Without hello the adapter sends nothing on `cu.usbmodem*`.
- Hello (`01 02 01 00`) → adapter answers `00 01 00` and `10 00` immediately. **From then on it is in
  "driver mode": headset audio stops** until the adapter is unplugged (replugging restores plain USB audio).
- The headset still links to the adapter on its own, but the adapter reports nothing and does not answer
  property reads: it waits for the rest of the driver's startup.
- So Earshot must **never send hello alone**. Either the full startup (below) or nothing.

Rest of the driver startup after hello (decoded, capture 05):
`00 18 10 10 10 10` · `20 00 00 00 52 0c f0 03 00 1a 03` · `20 00 00 00 52 0a f0 03 02 00 00` ·
`00 1f 80` · `00 1a a1 00 00 6f` · `00 02 00 1f <record>` · `00 05 00 23 <record>` · `00 03 01 00` · `00 20`.
`<record>` starts with the adapter's own UUID: its USB serial number byte-reversed
(`901c3cd2-…-006f93740150` → `50 01 74 93 6f 00 00 a1 7c 04 72 98 d2 3c 1c 90`), followed by 4 more bytes
*(guess: host or headset id)* and `4c 05` (Sony vendor id). `00 1a a1 00 00 6f` also uses serial bytes.
Which of these turns audio back on is not known yet.

### macOS test 2: full driver role works (2026-12-09)
`STARTUP=… CONNECT_A=… CONNECT_B=… python3 Tools/linkprobe.py` replayed the Windows driver exactly
(startup, then on the first `10 01` announcement the 4 accept messages, then on `18 82 03` the ack + 3 messages):

- the headset connected through the Mac host, **audio kept playing**,
- reads answered: battery `47` = 71 %, name "PULSE Elite", current EQ preset `03` (Audio Mode 1).

Connect sequence (decoded), host → adapter:
| When | Message |
|---|---|
| on `10 01 <headset>` | `20 00 00 00 52 0c f0 03 00 1a 02` · `00 02 00 1f <host record>` · `00 05 00 23 <headset addr 4> <host record>` · `00 06 <headset addr 4> 00` |
| on `18 82 03 …` | ack `10 03 00` · `20 00 00 00 52 0c f0 03 00 1a 01` · `00 02 00 1f <host record>` · `00 10 <codec bytes from 18 82 03> ` |

`<host record>` = adapter UUID (USB serial, byte-reversed, 16 bytes) + **4 host bytes** + `00 00 4c 05 …`.
The 4 host bytes differ per adapter (A: `65 d1 ef 37`, B: `9f dd 17 d6`), are only ever sent by the host,
are not stored in the Windows registry and are no common checksum of the serial.
**macOS test 3 (2026-12-09): replacing them with random bytes (`c8 a6 4f 8c`, no zero byte) works the same**:
audio stays on, battery/name/EQ answer. So the host bytes are a free host id: Earshot generates one per Mac
(non-zero bytes) and keeps it.
The headset address (`e4 54 39 87`) comes from the `10 01` announcement; the codec bytes from `18 82 03`.

### Authentication (adapter B)
When the PS Link app starts, it runs an exchange on adapter property `11 f0`: the host sends an EC P-256 public
key (`30 43 04 41 04 …`) and a 30-byte value, the adapter answers with an X.509 certificate chain and ECDSA
signatures (`30 45 02 21 …`) in 41-byte chunks. This proves the adapter is genuine, presumably for firmware updates.
Earshot does **not** do this. The headset traffic after it is unencrypted, so it seems not to gate anything
Earshot needs *(to verify on Mac)*.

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

`x` = `1` from the driver, `2` from the app (`yy` = `88` / `90` accordingly).

**Earshot must send writes as `61`** (tested on macOS 2026-12-09, adapter B). With `62` the adapter
accepts the write (`30 01 04 40 20 00`) but the headset ignores it and sends no echo: `62` belongs to the
PS Link app, which logs in first (see Authentication). With `61` the adapter answers `30 01 04 20 20 00`
and the headset obeys: sidetone and mic mute echo their new value, an EQ preset change is silent but
reads back correctly. EQ gains already went out as `61` on Windows.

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
| select preset | `20 62 00 00 52 18 fe 02 00 <idx>` (Earshot: `20 61 …`) |
| set gains of Audio Mode 1 | `20 61 00 00 52 18 fe 05 01 03 <b0> <b1> <b2>` |
| mic mute on / off | `20 62 00 00 52 11 fe 01 01` / `… 01 00` (Earshot: `20 61 …`) |
| sidetone | `20 62 00 00 52 21 fe 01 <0…0f>` (Earshot: `20 61 …`) |
| volume | `20 62 …` from the app, `20 61 00 00 52 14 fe 01 <0…0f>` from the driver |

## What Windows does
- **On connect** it reads props 00, 01, 10, 05, 03, 02, the EQ table, 14, 21, 1a, 16, 11, then writes volume.
- **Headset buttons** (volume, mic mute) arrive as prop 12 plus the new value of 14 or 11.
- **Windows mic mute** sends nothing: Windows mutes locally.
- **Mic boom and the PS Link button** send nothing.
- **Game/Chat balance** is not offered for the PULSE Elite.

## Implementation (Earshot 1.0)
`Sources/EarshotCore/LinkProtocol.swift` builds every message (tested byte for byte against capture 05 in
`Tests/EarshotCoreTests/LinkProtocolTests.swift`); `AdapterLink.swift` opens `/dev/cu.usbmodem*` of the
adapter, runs startup → accept headset → audio config, reads all properties and polls the battery every minute.
`eartool link [sidetone N] [eq N] [mute 0|1] [volume N]` runs the same link from the terminal and prints all traffic.

Open: adapter A (0ECC) was not tested on the Mac (its `00 1a` frame follows adapter B's rule);
what the adapter does after Earshot quits (it stays in driver mode; replugging restores plain audio).
