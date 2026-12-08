# Adapter protocol notes (USB 054C:0ECC)

Status: **not documented yet.** Everything below comes from passive reads on macOS (Phase 1).
No command has been sent to the adapter. Phase 3 fills this in from a USBPcap capture of the
official Windows software, and only commands seen exactly in that capture will ever be sent.

## Interfaces
| IF | Class | Use |
|---|---|---|
| 0 | HID (vendor pages 0xFF03, 0xFF00) | control messages, probably buttons/battery/settings |
| 1 | Audio Control | volume/mute units are **not** exposed to macOS |
| 2 / 3 | Audio Streaming | mic 1 ch 16-bit, headphones 2 ch 16-bit, 8–48 kHz |
| 4 / 5 | CDC-ACM ("SKY76302 Bulk Control/Data") | hidden `cu.usbmodem*`, likely firmware update. Never opened. |

## HID reports (from the report descriptor)
| Report ID | Types | Fields |
|---|---|---|
| 0xF0 | Feature, Input | 1 byte (value 0x50 seen) + 12 bits |
| 0xF1 | Feature | 256 bytes |
| 0xF2 / 0xF3 | Input, Output, Feature | usage 0x0A (4 bit, 0…15), 0x0B (0…6), 0x14 (12 bytes), 0x15 (32 or 256 bytes) |

0xF2/0xF3 look like a message transport: type / subtype / 12-byte header / payload.

## Passive capture on macOS
`IOHIDManagerOpen` works without an Input Monitoring prompt. With the headset on, pressing buttons and
changing the volume wheel produced **no input reports**. The adapter probably only reports after the
host sends an enable/handshake message (which the Windows app does). Raw capture: `docs/measurements/hid-capture-mac-2026-12-08.txt`.

## To do (Phase 3)
1. USBPcap on the ROG Ally while the Windows app starts, the headset connects, buttons are pressed,
   volume/battery change.
2. Decode the 0xF2/0xF3 messages, write them up here with the exact bytes.
3. Rebuild read-only first (battery, button events), then the minimal handshake, then optional settings.
