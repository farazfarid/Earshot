// Loads the RNNoise weights blob once and keeps it alive for the process lifetime
// (the C chains reference it directly).
// SPDX-License-Identifier: MIT
import Foundation

public final class RNNoiseModel {
    public static let shared = RNNoiseModel()
    public let data: Data?
    private let buffer: UnsafeMutableRawPointer?
    public let length: Int32

    private init() {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "rnnoise-weights", withExtension: "bin"),
            ProcessInfo.processInfo.environment["EARSHOT_RNNOISE_WEIGHTS"].map { URL(fileURLWithPath: $0) },
            URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("rnnoise-weights.bin"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/rnnoise-weights.bin"),
        ]
        var loaded: Data?
        for case let url? in candidates where FileManager.default.fileExists(atPath: url.path) {
            loaded = try? Data(contentsOf: url); if loaded != nil { break }
        }
        data = loaded
        if let d = loaded {
            let p = UnsafeMutableRawPointer.allocate(byteCount: d.count, alignment: 64)
            d.copyBytes(to: p.assumingMemoryBound(to: UInt8.self), count: d.count)
            buffer = p; length = Int32(d.count)
        } else { buffer = nil; length = 0 }
    }

    public var pointer: UnsafeRawPointer? { buffer.map { UnsafeRawPointer($0) } }
    public var isAvailable: Bool { buffer != nil }
}
