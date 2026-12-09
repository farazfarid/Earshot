// Minimal WAV reader/writer (PCM 16/24/32-bit int and 32-bit float, any channel count).
// SPDX-License-Identifier: MIT
import Foundation

public struct WAVAudio {
    public var sampleRate: Double
    public var channels: [[Float]]          // de-interleaved
    public var frames: Int { channels.first?.count ?? 0 }
    public init(sampleRate: Double, channels: [[Float]]) { self.sampleRate = sampleRate; self.channels = channels }

    public var mono: [Float] {
        guard channels.count > 1 else { return channels.first ?? [] }
        var m = [Float](repeating: 0, count: frames)
        for c in channels { for i in 0..<frames { m[i] += c[i] / Float(channels.count) } }
        return m
    }
}

public enum WAVError: Error { case notWAV, unsupported(String), truncated }

public enum WAV {
    public static func read(_ url: URL) throws -> WAVAudio {
        let d = try Data(contentsOf: url)
        guard d.count >= 12, String(data: d[0..<4], encoding: .ascii) == "RIFF", String(data: d[8..<12], encoding: .ascii) == "WAVE" else { throw WAVError.notWAV }
        func u16(_ o: Int) -> Int { Int(d[o]) | Int(d[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        var off = 12, fmtTag = 0, ch = 0, rate = 0, bits = 0
        var dataRange: Range<Int>?
        while off + 8 <= d.count {
            let id = String(data: d[off..<off + 4], encoding: .ascii) ?? ""
            let len = u32(off + 4)
            let body = off + 8
            if id == "fmt " {
                fmtTag = u16(body); ch = u16(body + 2); rate = u32(body + 4); bits = u16(body + 14)
                if fmtTag == 0xFFFE, len >= 26 { fmtTag = u16(body + 24) }   // WAVE_FORMAT_EXTENSIBLE sub-format
            } else if id == "data" {
                dataRange = body..<min(d.count, body + len)
            }
            off = body + len + (len & 1)
        }
        guard let r = dataRange, ch > 0 else { throw WAVError.truncated }
        let bps = bits / 8
        let frames = r.count / (bps * ch)
        var out = [[Float]](repeating: [Float](repeating: 0, count: frames), count: ch)
        try d.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let base = raw.baseAddress!.advanced(by: r.lowerBound)
            for f in 0..<frames {
                for c in 0..<ch {
                    let p = base.advanced(by: (f * ch + c) * bps)
                    let v: Float
                    switch (fmtTag, bits) {
                    case (1, 16): v = Float(p.loadUnaligned(as: Int16.self)) / 32768
                    case (1, 24):
                        let b = p.assumingMemoryBound(to: UInt8.self)
                        var i = Int32(b[0]) | Int32(b[1]) << 8 | Int32(b[2]) << 16
                        if i & 0x800000 != 0 { i |= ~0xFFFFFF }
                        v = Float(i) / 8388608
                    case (1, 32): v = Float(p.loadUnaligned(as: Int32.self)) / 2147483648
                    case (3, 32): v = p.loadUnaligned(as: Float.self)
                    default: throw WAVError.unsupported("format \(fmtTag), \(bits) bit")
                    }
                    out[c][f] = v
                }
            }
        }
        return WAVAudio(sampleRate: Double(rate), channels: out)
    }

    /// Writes 24-bit PCM (good for listening tests, plays everywhere).
    public static func write(_ a: WAVAudio, to url: URL, bits: Int = 24) throws {
        let ch = a.channels.count, frames = a.frames, bps = bits / 8
        var d = Data()
        func put32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func put16(_ v: Int) { var x = UInt16(v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        let dataLen = frames * ch * bps
        d.append("RIFF".data(using: .ascii)!); put32(36 + dataLen); d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!); put32(16); put16(1); put16(ch); put32(Int(a.sampleRate))
        put32(Int(a.sampleRate) * ch * bps); put16(ch * bps); put16(bits)
        d.append("data".data(using: .ascii)!); put32(dataLen)
        var body = [UInt8](repeating: 0, count: dataLen)
        var o = 0
        for f in 0..<frames {
            for c in 0..<ch {
                let x = max(-1, min(1, a.channels[c][f]))
                if bits == 16 {
                    let i = Int16(max(-32768, min(32767, (x * 32768).rounded())))
                    body[o] = UInt8(truncatingIfNeeded: i); body[o + 1] = UInt8(truncatingIfNeeded: i >> 8)
                } else {
                    let i = Int32(max(-8388608, min(8388607, (x * 8388608).rounded())))
                    body[o] = UInt8(truncatingIfNeeded: i); body[o + 1] = UInt8(truncatingIfNeeded: i >> 8); body[o + 2] = UInt8(truncatingIfNeeded: i >> 16)
                }
                o += bps
            }
        }
        d.append(contentsOf: body)
        try d.write(to: url)
    }
}
