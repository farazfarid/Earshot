// Connects a hidden virtual device to the real USB adapter through a private aggregate device.
// The adapter is the clock master; the virtual device gets drift compensation, so the two clocks
// never drift apart. The IOProc itself is C (CPulseDSP), so the real-time thread never runs Swift.
// Architecture from Eolyra's Bridge.swift (MIT, github.com/dinoblack/Eolyra).
// SPDX-License-Identifier: MIT
import CoreAudio
import CPulseDSP
import Foundation

public enum BridgeError: Error, CustomStringConvertible {
    case coreAudio(String, OSStatus)
    public var description: String {
        switch self { case let .coreAudio(what, st): return "\(what) failed (OSStatus \(st))" }
    }
}

public final class Bridge {
    public let label: String
    private let ioproc: AudioDeviceIOProc
    private let context: UnsafeMutableRawPointer
    public private(set) var isRunning = false
    public private(set) var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?

    public init(label: String, ioproc: @escaping AudioDeviceIOProc, context: UnsafeMutableRawPointer) {
        self.label = label
        self.ioproc = ioproc
        self.context = context
    }

    deinit { stop() }

    /// `clockUID`: real adapter device (clock master). `virtualUID`: hidden side of the virtual driver.
    public func start(clockUID: String, virtualUID: String, bufferFrames: UInt32) throws {
        stop()
        let desc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Pulse for Mac Bridge (\(label))",
            kAudioAggregateDeviceUIDKey: "com.farazfarid.pulseformac.bridge.\(label).\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceMainSubDeviceKey: clockUID,
            kAudioAggregateDeviceClockDeviceKey: clockUID,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: clockUID, kAudioSubDeviceDriftCompensationKey: 0],
                [kAudioSubDeviceUIDKey: virtualUID, kAudioSubDeviceDriftCompensationKey: 1],
            ],
        ]
        var agg = AudioObjectID(kAudioObjectUnknown)
        var st = AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg)
        guard st == noErr else { throw BridgeError.coreAudio("create aggregate device", st) }
        aggregate = agg
        AudioHW.setBufferFrameSize(agg, bufferFrames)

        st = AudioDeviceCreateIOProcID(agg, ioproc, context, &procID)
        guard st == noErr else { stop(); throw BridgeError.coreAudio("create IOProc", st) }
        st = AudioDeviceStart(agg, procID)
        guard st == noErr else { stop(); throw BridgeError.coreAudio("start IO", st) }
        isRunning = true
        Log.info("bridge \(label) started (in \(AudioHW.channelCount(agg, input: true)) ch, out \(AudioHW.channelCount(agg, input: false)) ch, \(bufferFrames) frames)")
    }

    public func stop() {
        if aggregate != kAudioObjectUnknown {
            if let p = procID {
                AudioDeviceStop(aggregate, p)
                AudioDeviceDestroyIOProcID(aggregate, p)
            }
            AudioHardwareDestroyAggregateDevice(aggregate)
            if isRunning { Log.info("bridge \(label) stopped") }
        }
        procID = nil
        aggregate = AudioObjectID(kAudioObjectUnknown)
        isRunning = false
    }
}

/// Small in-memory log (shown in the diagnostics view) mirrored to the unified log.
public enum Log {
    private static let lock = NSLock()
    private static var lines: [String] = []
    public static func info(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        let line = "\(f.string(from: Date()))  \(s)"
        lock.lock(); lines.append(line); if lines.count > 400 { lines.removeFirst(lines.count - 400) }; lock.unlock()
        NSLog("[PulseForMac] %@", s)
    }
    public static var all: [String] { lock.lock(); defer { lock.unlock() }; return lines }
}
