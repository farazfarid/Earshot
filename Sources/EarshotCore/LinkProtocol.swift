// Control-channel protocol of the PlayStation Link adapter (bulk interface 5, /dev/cu.usbmodem* on macOS).
// Every message here is built from bytes captured from the official Windows driver (PROTOCOL.md). The only
// values that change per setup are the adapter id (its USB serial number), a host id Earshot picks itself,
// the headset address the adapter announces and the audio offer the headset sends. Pure functions, no I/O.
// SPDX-License-Identifier: MIT
import Foundation

public enum COBS {
    public static func encode(_ data: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [], block: [UInt8] = []
        for b in data {
            if b == 0 { out.append(UInt8(block.count + 1)); out += block; block = [] }
            else {
                block.append(b)
                if block.count == 254 { out.append(255); out += block; block = [] }
            }
        }
        out.append(UInt8(block.count + 1)); out += block
        return out
    }

    /// Decodes one frame (without its trailing 00). Returns nil on a malformed frame.
    public static func decode(_ frame: [UInt8]) -> [UInt8]? {
        var out: [UInt8] = [], i = 0
        while i < frame.count {
            let code = Int(frame[i]); i += 1
            guard code > 0, i + code - 1 <= frame.count else { return nil }
            out += frame[i..<(i + code - 1)]; i += code - 1
            if code < 255 && i < frame.count { out.append(0) }
        }
        return out
    }

    /// Frame as written to the wire: COBS + 00 delimiter.
    public static func frame(_ message: [UInt8]) -> [UInt8] { encode(message) + [0] }
}

/// Identities that go into the host record.
public struct LinkIDs: Equatable {
    /// The adapter's USB serial number as raw bytes (16), e.g. from "901c3cd2-9872-047c-a100-006f93740150".
    public let serial: [UInt8]
    /// 4 host bytes, free to choose (non-zero); Earshot generates them once per Mac.
    public let host: [UInt8]

    public init?(serialNumber: String, host: [UInt8]) {
        let hex = serialNumber.filter(\.isHexDigit)
        guard hex.count == 32, host.count == 4 else { return nil }
        var b: [UInt8] = []
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            guard let v = UInt8(hex[idx..<next], radix: 16) else { return nil }
            b.append(v); idx = next
        }
        serial = b; self.host = host
    }

    /// The adapter id as it appears in records: the serial byte-reversed.
    public var adapterUUID: [UInt8] { serial.reversed() }
}

public enum LinkFrames {
    // MARK: host → adapter (decoded messages)

    static func record(_ ids: LinkIDs, state: UInt8) -> [UInt8] {
        ids.adapterUUID + ids.host + [0x00, 0x00, 0x4c, 0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, state]
    }

    /// Driver startup, sent once after opening the port (capture 05, t = 18.1 s).
    public static func startup(_ ids: LinkIDs) -> [[UInt8]] {
        [
            [0x00, 0x01],
            [0x00, 0x18, 0x10, 0x10, 0x10, 0x10],
            [0x20, 0x00, 0x00, 0x00, 0x52, 0x0c, 0xf0, 0x03, 0x00, 0x1a, 0x03],
            [0x20, 0x00, 0x00, 0x00, 0x52, 0x0a, 0xf0, 0x03, 0x02, 0x00, 0x00],
            [0x00, 0x1f, 0x80],
            [0x00, 0x1a] + Array(ids.serial[8..<12]),
            [0x00, 0x02, 0x00, 0x1f] + record(ids, state: 0),
            [0x00, 0x05, 0x00, 0x23, 0x00, 0x00, 0x00, 0x00] + record(ids, state: 0),
            [0x00, 0x03, 0x01, 0x00],
            [0x00, 0x20],
        ]
    }

    /// Accepts the headset the adapter announces in `10 01 <addr 4> …` (capture 05, t = 80.75 s).
    public static func acceptHeadset(_ ids: LinkIDs, address: [UInt8]) -> [[UInt8]] {
        [
            [0x20, 0x00, 0x00, 0x00, 0x52, 0x0c, 0xf0, 0x03, 0x00, 0x1a, 0x02],
            [0x00, 0x02, 0x00, 0x1f] + record(ids, state: 1),
            [0x00, 0x05, 0x00, 0x23] + address.reversed() + record(ids, state: 1),
            [0x00, 0x06] + address + [0x00],
        ]
    }

    /// Sent when the headset reports `18 82 03 …` (connected), before the audio configuration.
    public static func headsetConnected(_ ids: LinkIDs) -> [[UInt8]] {
        [
            [0x10, 0x03, 0x00],
            [0x20, 0x00, 0x00, 0x00, 0x52, 0x0c, 0xf0, 0x03, 0x00, 0x1a, 0x01],
            [0x00, 0x02, 0x00, 0x1f] + record(ids, state: 0),
        ]
    }

    /// Audio configuration answering the headset's offer: `18 82 03 …` (62 bytes) and `18 01 <4>`.
    /// Windows answers `00 10 <offer[44] & ~0x10> <offer[45...61]> <tail>`.
    public static func audioConfig(offer: [UInt8], tail: [UInt8]) -> [UInt8]? {
        guard offer.count == 62, offer.starts(with: [0x18, 0x82, 0x03]), offer[44] & 0xf0 == 0xf0,
              tail.count == 6, tail.starts(with: [0x18, 0x01]) else { return nil }
        return [0x00, 0x10, offer[44] & ~0x10] + Array(offer[45..<62]) + Array(tail[2..<6])
    }

    public static func ackStatus(_ type: UInt8) -> [UInt8] { [0x10, type, 0x00] }
    public static let ackProperty: [UInt8] = [0x30, 0x01]

    // MARK: headset properties

    public static func read(_ prop: UInt8) -> [UInt8] { [0x20, 0x61, 0x00, 0x00, 0x52, 0x00, 0xfe, 0x03, prop, 0xfe, 0x00] }
    public static let readEQSelection: [UInt8] = [0x20, 0x61, 0x00, 0x00, 0x52, 0x00, 0xfe, 0x04, 0x18, 0xfe, 0x01, 0x00]
    public static func readEQGains(_ preset: UInt8) -> [UInt8] { [0x20, 0x61, 0x00, 0x00, 0x52, 0x00, 0xfe, 0x05, 0x18, 0xfe, 0x02, 0x01, preset] }
    public static func readEQName(_ preset: UInt8) -> [UInt8] { [0x20, 0x61, 0x00, 0x00, 0x52, 0x00, 0xfe, 0x05, 0x18, 0xfe, 0x02, 0x02, preset] }

    /// Writes with the driver's sender byte 0x61. The PS Link app uses 0x62, but the headset only obeys 0x62
    /// after the app's own login; the adapter accepts 0x62 from Earshot and the headset ignores it (tested 2026-12-09).
    public static func write(_ prop: UInt8, _ data: [UInt8], sender: UInt8 = 0x61) -> [UInt8] {
        [0x20, sender, 0x00, 0x00, 0x52, prop, 0xfe, UInt8(data.count)] + data
    }
    public static func setMicMuted(_ on: Bool) -> [UInt8] { write(Prop.micMute, [on ? 1 : 0]) }
    public static func setVolume(_ v: Int) -> [UInt8] { write(Prop.volume, [UInt8(max(0, min(15, v)))]) }
    public static func setSidetone(_ v: Int) -> [UInt8] { write(Prop.sidetone, [UInt8(max(0, min(15, v)))]) }
    public static func selectEQ(_ preset: UInt8) -> [UInt8] { write(Prop.eq, [0x00, preset]) }
    public static func setEQGains(_ preset: UInt8, _ gains: [Int]) -> [UInt8] { write(Prop.eq, [0x01, preset] + EQGains.pack(gains)) }
}

public enum Prop {
    public static let name: UInt8 = 0x03
    public static let battery: UInt8 = 0x10
    public static let micMute: UInt8 = 0x11
    public static let button: UInt8 = 0x12
    public static let volume: UInt8 = 0x14
    public static let micLevel: UInt8 = 0x16
    public static let eq: UInt8 = 0x18
    public static let sidetone: UInt8 = 0x21
}

/// Five bands (Bass, Low, Mid, High, Treble), −6…+6 dB as signed nibbles: b0 = Bass | Low<<4, b1 = Mid | High<<4, b2 = Treble.
public enum EQGains {
    public static let bandCount = 5
    public static func pack(_ g: [Int]) -> [UInt8] {
        let n = (0..<5).map { UInt8(bitPattern: Int8(max(-6, min(6, $0 < g.count ? g[$0] : 0)))) & 0x0f }
        return [n[0] | n[1] << 4, n[2] | n[3] << 4, n[4]]
    }
    public static func unpack(_ b: [UInt8]) -> [Int] {
        guard b.count >= 3 else { return Array(repeating: 0, count: 5) }
        func s(_ x: UInt8) -> Int { let v = Int(x & 0x0f); return v >= 8 ? v - 16 : v }
        return [s(b[0]), s(b[0] >> 4), s(b[1]), s(b[1] >> 4), s(b[2])]
    }
}

/// Adapter → host messages Earshot reacts to.
public enum LinkMessage: Equatable {
    case helloReply
    /// `10 <type> …`: link status. 00 idle, 01 headset announced, 06 headset off, 08 link up.
    case status(type: UInt8, payload: [UInt8])
    /// `18 82 03 …` headset connected (audio offer) and its `18 01 …` tail.
    case headsetOffer([UInt8])
    case headsetOfferTail([UInt8])
    /// `20 20 xx 23 <prop> <group> <len> <data>`: a property value (fe = headset, f0 = adapter).
    case property(prop: UInt8, group: UInt8, data: [UInt8])
    case accepted
    case other([UInt8])

    public static func parse(_ d: [UInt8]) -> LinkMessage {
        guard let first = d.first else { return .other(d) }
        switch first {
        case 0x00 where d == [0x00, 0x01, 0x00]: return .helloReply
        case 0x10 where d.count >= 2: return .status(type: d[1], payload: Array(d.dropFirst(2)))
        case 0x18 where d.starts(with: [0x18, 0x82, 0x03]): return .headsetOffer(d)
        case 0x18 where d.starts(with: [0x18, 0x01]): return .headsetOfferTail(d)
        case 0x20 where d.count >= 7 && d[1] == 0x20 && d[3] == 0x23:
            let len = Int(d[6]), data = Array(d.dropFirst(7))
            return .property(prop: d[4], group: d[5], data: Array(data.prefix(len)))
        case 0x30 where d.count >= 2 && d[1] == 0x01 && d.count > 2: return .accepted
        default: return .other(d)
        }
    }
}
