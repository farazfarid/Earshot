// Offline processing (tests, CLI, sample generation).
// SPDX-License-Identifier: MIT
import CEarshotDSP
import Foundation

public enum Offline {
    /// Runs mono audio through the mic chain (latency-compensated).
    public static func processMic(_ input: [Float], rate: Double, settings: MicSettings, bypass: Bool = false, block: Int = 512) -> [Float] {
        var out = [Float](repeating: 0, count: input.count)
        var p = settings.cParams(bypass: bypass)
        let m = RNNoiseModel.shared
        input.withUnsafeBufferPointer { inp in
            out.withUnsafeMutableBufferPointer { o in
                es_mic_process_offline(&p, rate, m.pointer, m.length, inp.baseAddress, o.baseAddress, UInt32(input.count), UInt32(block))
            }
        }
        return out
    }
}
