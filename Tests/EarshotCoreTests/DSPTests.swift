// Unit tests for the DSP chains and helpers (run with scripts/test.sh or `swift test`).
// SPDX-License-Identifier: MIT
import CEarshotDSP
import Foundation
@testable import EarshotCore
import XCTest

final class DSPTests: XCTestCase {
    let rate = 48000.0

    func sine(_ hz: Double, _ amp: Float, seconds: Double) -> [Float] {
        (0..<Int(rate * seconds)).map { amp * Float(sin(2 * .pi * hz * Double($0) / rate)) }
    }
    func rmsDB(_ x: ArraySlice<Float>) -> Double {
        let p = x.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(x.count, 1))
        return 10 * log10(max(p, 1e-20))
    }

    func testWAVRoundTrip() throws {
        let x = sine(440, 0.5, seconds: 0.1)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("earshot-test.wav")
        try WAV.write(WAVAudio(sampleRate: rate, channels: [x]), to: url)
        let y = try WAV.read(url)
        XCTAssertEqual(y.sampleRate, rate)
        XCTAssertEqual(y.frames, x.count)
        let err = zip(x, y.mono).map { abs($0 - $1) }.max() ?? 1
        XCTAssertLessThan(err, 1e-5)   // 24-bit
    }

    func testBypassIsTransparent() {
        let x = sine(1000, 0.3, seconds: 1)
        let y = Offline.processMic(x, rate: rate, settings: MicPresets.calls, bypass: true)
        XCTAssertEqual(y.count, x.count)
        let err = zip(x, y).dropFirst(4800).map { abs($0 - $1) }.max() ?? 1
        XCTAssertLessThan(err, 1e-4, "bypass must be sample-aligned and unchanged")
    }

    func testMicLimiterHoldsCeiling() {
        var s = MicPresets.neutral
        s.nsOn = false; s.inputGainDB = 20; s.limiterOn = true; s.limiterCeilingDB = -1
        let y = Offline.processMic(sine(300, 0.9, seconds: 1), rate: rate, settings: s)
        let peak = y.dropFirst(4800).map { abs($0) }.max() ?? 0
        XCTAssertLessThanOrEqual(20 * log10(Double(peak)), -0.95)
    }

    func testHighPassRemovesRumble() {
        var s = MicPresets.neutral
        s.nsOn = false; s.gateOn = false; s.agcOn = false; s.compOn = false; s.deessOn = false; s.eqOn = false
        s.hpfOn = true; s.hpfHz = 80
        let y = Offline.processMic(sine(20, 0.3, seconds: 1), rate: rate, settings: s)
        XCTAssertLessThan(rmsDB(y.dropFirst(9600)) - rmsDB(sine(20, 0.3, seconds: 1)[9600...]), -15)
    }

    func testNoiseSuppressionReducesNoise() throws {
        try XCTSkipUnless(RNNoiseModel.shared.isAvailable, "RNNoise weights not found")
        var s = MicPresets.neutral
        s.nsOn = true; s.nsStrength = 1; s.gateOn = false; s.agcOn = false; s.compOn = false
        var g = SystemRandomNumberGenerator()
        let noise = (0..<Int(rate * 2)).map { _ in Float.random(in: -0.05...0.05, using: &g) }
        let y = Offline.processMic(noise, rate: rate, settings: s)
        XCTAssertLessThan(rmsDB(y.dropFirst(24000)) - rmsDB(noise[24000...]), -20)
    }

    func testFlatEQResponseIsZero() {
        var p = HeadphoneSettings().cParams(sidetone: SidetoneSettings())
        for hz in [50.0, 1000, 10000] { XCTAssertEqual(Double(es_out_eq_response_db(&p, rate, hz)), 0, accuracy: 0.01) }
    }

    func testBassPresetBoostsLows() {
        var h = HeadphoneSettings(); h.eqOn = true
        h.eqGainsDB = EQPresets.all.first { $0.id == "bass" }!.gains
        var p = h.cParams(sidetone: SidetoneSettings())
        XCTAssertGreaterThan(Double(es_out_eq_response_db(&p, rate, 40)), 4)
        XCTAssertEqual(Double(es_out_eq_response_db(&p, rate, 4000)), 0, accuracy: 0.5)
    }

    func testOutputChainLimiterAndBalance() {
        let c = es_out_create(rate)!
        defer { es_out_destroy(c) }
        var h = HeadphoneSettings(); h.balance = -1; h.limiterOn = true
        var p = h.cParams(sidetone: SidetoneSettings())
        es_out_set_params(c, &p)
        var buf = [Float](repeating: 0, count: 2 * 4800)
        for i in 0..<4800 { let v = 1.5 * Float(sin(2 * .pi * 500 * Double(i) / rate)); buf[2 * i] = v; buf[2 * i + 1] = v }
        buf.withUnsafeMutableBufferPointer { b in
            for off in stride(from: 0, to: 4800, by: 480) { es_out_process(c, b.baseAddress! + 2 * off, 480, nil) }
        }
        let left = stride(from: 2 * 960, to: buf.count, by: 2).map { abs(buf[$0]) }.max()!
        let right = stride(from: 2 * 960 + 1, to: buf.count, by: 2).map { abs(buf[$0]) }.max()!
        XCTAssertLessThanOrEqual(left, 0.967)        // limiter ceiling (−0.3 dBFS)
        XCTAssertLessThan(right, 0.01)               // balance fully left
    }

    func testPresetsRoundTripThroughJSON() throws {
        for p in MicPresets.all {
            let d = try JSONEncoder().encode(p.settings)
            XCTAssertEqual(try JSONDecoder().decode(MicSettings.self, from: d), p.settings)
            XCTAssertEqual(MicPresets.id(for: p.settings), p.id)
        }
    }
}
