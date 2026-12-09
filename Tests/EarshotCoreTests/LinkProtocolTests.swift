// The control messages Earshot sends must equal, byte for byte, what the Windows driver sent in
// capture 05 (adapter B, PROTOCOL.md). Raw wire bytes, COBS-encoded, copied from the capture.
// SPDX-License-Identifier: MIT
@testable import EarshotCore
import XCTest

final class LinkProtocolTests: XCTestCase {
    // Adapter B from capture 05 and the host id the Windows PC used.
    let ids = LinkIDs(serialNumber: "901c3cd2-9872-047c-a100-006f93740150", host: [0x9f, 0xdd, 0x17, 0xd6])!
    let headset: [UInt8] = [0xe4, 0x54, 0x39, 0x87]

    func hex(_ s: String) -> [UInt8] { s.split(separator: " ").map { UInt8($0, radix: 16)! } }
    func wire(_ messages: [[UInt8]]) -> [[UInt8]] { messages.map(COBS.frame) }

    func testStartupMatchesCapture() {
        let expected = [
            "01 02 01 00",
            "01 06 18 10 10 10 10 00",
            "02 20 01 01 05 52 0c f0 03 03 1a 03 00",
            "02 20 01 01 06 52 0a f0 03 02 01 01 00",
            "01 03 1f 80 00",
            "01 03 1a a1 01 02 6f 00",
            "01 02 02 07 1f 50 01 74 93 6f 01 0e a1 7c 04 72 98 d2 3c 1c 90 9f dd 17 d6 01 03 4c 05 01 01 01 01 02 02 01 00",
            "01 02 05 02 23 01 01 01 06 50 01 74 93 6f 01 0e a1 7c 04 72 98 d2 3c 1c 90 9f dd 17 d6 01 03 4c 05 01 01 01 01 02 02 01 00",
            "01 03 03 01 01 00",
            "01 02 20 00",
        ].map(hex)
        XCTAssertEqual(wire(LinkFrames.startup(ids)), expected)
    }

    func testAcceptHeadsetMatchesCapture() {
        let expected = [
            "02 20 01 01 05 52 0c f0 03 03 1a 02 00",
            "01 02 02 07 1f 50 01 74 93 6f 01 0e a1 7c 04 72 98 d2 3c 1c 90 9f dd 17 d6 01 03 4c 05 01 01 01 01 03 02 01 00",
            "01 02 05 0b 23 87 39 54 e4 50 01 74 93 6f 01 0e a1 7c 04 72 98 d2 3c 1c 90 9f dd 17 d6 01 03 4c 05 01 01 01 01 03 02 01 00",
            "01 06 06 e4 54 39 87 01 00",
        ].map(hex)
        XCTAssertEqual(wire(LinkFrames.acceptHeadset(ids, address: headset)), expected)
    }

    func testConnectedAndAudioConfigMatchCapture() {
        let connected = wire(LinkFrames.headsetConnected(ids))
        XCTAssertEqual(connected[0], COBS.frame([0x10, 0x03, 0x00]))
        XCTAssertEqual(Array(connected.dropFirst()), [
            "02 20 01 01 05 52 0c f0 03 03 1a 01 00",
            "01 02 02 07 1f 50 01 74 93 6f 01 0e a1 7c 04 72 98 d2 3c 1c 90 9f dd 17 d6 01 03 4c 05 01 01 01 01 02 02 01 00",
        ].map(hex))

        let offer = hex("18 82 03 e4 54 39 87 10 00 00 00 00 00 00 33 50 01 13 51 87 39 54 e4 5c 04 38 46 0a e9 1a 90 ce 0e 4c 05 06 02 10 00 00 01 00 02 01 f2 00 44 00 02 01 04 10 04 50 82 02 04 08 00 80 43 82")
        let tail = hex("18 01 11 34 08 00")
        let cfg = LinkFrames.audioConfig(offer: offer, tail: tail)
        XCTAssertEqual(cfg.map(COBS.frame), hex("01 03 10 e2 02 44 0b 02 01 04 10 04 50 82 02 04 08 07 80 43 82 11 34 08 01 00"))
        XCTAssertNil(LinkFrames.audioConfig(offer: Array(offer.dropLast()), tail: tail))
    }

    func testWritesMatchPSLinkApp() {
        XCTAssertEqual(LinkFrames.setMicMuted(true), hex("20 61 00 00 52 11 fe 01 01"))
        XCTAssertEqual(LinkFrames.setMicMuted(false), hex("20 61 00 00 52 11 fe 01 00"))
        XCTAssertEqual(LinkFrames.setSidetone(9), hex("20 61 00 00 52 21 fe 01 09"))
        XCTAssertEqual(LinkFrames.setVolume(20), hex("20 61 00 00 52 14 fe 01 0f"))
        XCTAssertEqual(LinkFrames.selectEQ(3), hex("20 61 00 00 52 18 fe 02 00 03"))
        XCTAssertEqual(LinkFrames.setEQGains(3, [3, 2, 0, 0, 0]), hex("20 61 00 00 52 18 fe 05 01 03 23 00 00"))
    }

    func testEQGains() {
        // Factory presets as the headset reports them: Bass Boost 23 00 00, Shooter 0f 32 00.
        XCTAssertEqual(EQGains.unpack([0x23, 0x00, 0x00]), [3, 2, 0, 0, 0])
        XCTAssertEqual(EQGains.unpack([0x0f, 0x32, 0x00]), [-1, 0, 2, 3, 0])
        for g in [[-6, 6, 0, -3, 5], [6, -6, 1, 2, -1], [0, 0, 0, 0, 0]] {
            XCTAssertEqual(EQGains.unpack(EQGains.pack(g)), g)
        }
        XCTAssertEqual(EQGains.pack([9, -9, 0, 0, 0]), EQGains.pack([6, -6, 0, 0, 0]))
    }

    func testCOBSRoundTrip() {
        for m in [[UInt8](), [0], [0, 0], [1, 2, 3], Array(repeating: 7, count: 300), (0..<600).map { UInt8($0 % 256) }] {
            let enc = COBS.encode(m)
            XCTAssertFalse(enc.contains(0))
            XCTAssertEqual(COBS.decode(enc), m)
        }
        XCTAssertNil(COBS.decode([0x05, 0x01]))
    }

    func testParse() {
        XCTAssertEqual(LinkMessage.parse(hex("20 20 05 23 10 fe 01 48")), .property(prop: 0x10, group: 0xfe, data: [0x48]))
        XCTAssertEqual(LinkMessage.parse(hex("10 01 e4 54 39 87")), .status(type: 1, payload: headset))
        XCTAssertEqual(LinkMessage.parse(hex("00 01 00")), .helloReply)
        if case .headsetOffer = LinkMessage.parse(hex("18 82 03 00")) {} else { XCTFail() }
    }

    func testHostIDHasNoZeros() {
        let h = AdapterLink.hostID()
        XCTAssertEqual(h.count, 4)
        XCTAssertFalse(h.contains(0))
        XCTAssertEqual(AdapterLink.hostID(), h)
    }
}
