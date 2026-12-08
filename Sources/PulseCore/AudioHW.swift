// CoreAudio property helpers. Based on Eolyra's AudioHW.swift (MIT, github.com/dinoblack/Eolyra).
// SPDX-License-Identifier: MIT
import CoreAudio
import Foundation

/// Thin helpers over the CoreAudio property API.
public enum AudioHW {
    public static let system = AudioObjectID(kAudioObjectSystemObject)

    public static func addr(_ sel: AudioObjectPropertySelector,
                     _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                     _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: element)
    }

    public static func get<T>(_ obj: AudioObjectID, _ address: AudioObjectPropertyAddress, _ initial: T) -> T? {
        var a = address
        guard AudioObjectHasProperty(obj, &a) else { return nil }
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let st = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(obj, &a, 0, nil, &size, $0) }
        return st == noErr ? value : nil
    }

    @discardableResult
    public static func set<T>(_ obj: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: T) -> Bool {
        var a = address
        var v = value
        let size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &v) { AudioObjectSetPropertyData(obj, &a, 0, nil, size, $0) } == noErr
    }

    public static func string(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
        var a = addr(sel)
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &ref) == noErr, let s = ref else { return nil }
        return s.takeRetainedValue() as String
    }

    public static func uid(_ dev: AudioDeviceID) -> String? { string(dev, kAudioDevicePropertyDeviceUID) }
    public static func name(_ dev: AudioDeviceID) -> String? { string(dev, kAudioObjectPropertyName) }

    public static func deviceIDs() -> [AudioDeviceID] {
        var a = addr(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    /// Resolves a UID to a device ID (works for hidden devices too).
    public static func device(uid: String) -> AudioDeviceID? {
        var a = addr(kAudioHardwarePropertyTranslateUIDToDevice)
        var cfUID = uid as CFString
        var dev = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let st = withUnsafeMutablePointer(to: &cfUID) {
            AudioObjectGetPropertyData(system, &a, UInt32(MemoryLayout<CFString>.size), $0, &size, &dev)
        }
        return st == noErr && dev != kAudioObjectUnknown ? dev : nil
    }

    public static func channelCount(_ dev: AudioDeviceID, input: Bool) -> Int {
        var a = addr(kAudioDevicePropertyStreamConfiguration,
                     input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(dev, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    // MARK: default devices

    public enum Role { case output, input, system }

    private static func selector(_ role: Role) -> AudioObjectPropertySelector {
        switch role {
        case .output: return kAudioHardwarePropertyDefaultOutputDevice
        case .input: return kAudioHardwarePropertyDefaultInputDevice
        case .system: return kAudioHardwarePropertyDefaultSystemOutputDevice
        }
    }

    public static func defaultDevice(_ role: Role) -> AudioDeviceID? {
        get(system, addr(selector(role)), AudioDeviceID(0))
    }

    @discardableResult
    public static func setDefaultDevice(_ role: Role, _ dev: AudioDeviceID) -> Bool {
        set(system, addr(selector(role)), dev)
    }

    // MARK: volume / mute

    private static func scope(input: Bool) -> AudioObjectPropertyScope {
        input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
    }

    public static func volume(_ dev: AudioDeviceID, input: Bool) -> Float? {
        get(dev, addr(kAudioDevicePropertyVolumeScalar, scope(input: input)), Float32(0))
    }

    public static func setVolume(_ dev: AudioDeviceID, input: Bool, _ v: Float) {
        set(dev, addr(kAudioDevicePropertyVolumeScalar, scope(input: input)), Float32(max(0, min(1, v))))
    }

    public static func isMuted(_ dev: AudioDeviceID, input: Bool) -> Bool {
        (get(dev, addr(kAudioDevicePropertyMute, scope(input: input)), UInt32(0)) ?? 0) != 0
    }

    public static func setMuted(_ dev: AudioDeviceID, input: Bool, _ m: Bool) {
        set(dev, addr(kAudioDevicePropertyMute, scope(input: input)), UInt32(m ? 1 : 0))
    }

    public static func isRunningSomewhere(_ dev: AudioDeviceID) -> Bool {
        (get(dev, addr(kAudioDevicePropertyDeviceIsRunningSomewhere), UInt32(0)) ?? 0) != 0
    }

    public static func nominalSampleRate(_ dev: AudioDeviceID) -> Float64? {
        get(dev, addr(kAudioDevicePropertyNominalSampleRate), Float64(0))
    }

    public static func setNominalSampleRate(_ dev: AudioDeviceID, _ rate: Float64) {
        set(dev, addr(kAudioDevicePropertyNominalSampleRate), rate)
    }

    // MARK: listeners

    public final class Listener {
        let obj: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
        public init(_ obj: AudioObjectID, _ address: AudioObjectPropertyAddress, _ handler: @escaping () -> Void) {
            self.obj = obj
            self.address = address
            self.block = { _, _ in handler() }
            AudioObjectAddPropertyListenerBlock(obj, &self.address, DispatchQueue.main, block)
        }
        deinit { AudioObjectRemovePropertyListenerBlock(obj, &address, DispatchQueue.main, block) }
    }
}

// MARK: - Pulse for Mac additions

public extension AudioHW {
    static func modelUID(_ dev: AudioDeviceID) -> String? { string(dev, kAudioDevicePropertyModelUID) }
    static func manufacturer(_ dev: AudioDeviceID) -> String? { string(dev, kAudioObjectPropertyManufacturer) }

    static func isHidden(_ dev: AudioDeviceID) -> Bool {
        (get(dev, addr(kAudioDevicePropertyIsHidden), UInt32(0)) ?? 0) != 0
    }

    static func transportType(_ dev: AudioDeviceID) -> UInt32 {
        get(dev, addr(kAudioDevicePropertyTransportType), UInt32(0)) ?? 0
    }

    static func availableSampleRates(_ dev: AudioDeviceID) -> [Double] {
        var a = addr(kAudioDevicePropertyAvailableNominalSampleRates)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(dev, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ranges = [AudioValueRange](repeating: AudioValueRange(), count: Int(size) / MemoryLayout<AudioValueRange>.size)
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &ranges) == noErr else { return [] }
        return ranges.map(\.mMinimum)
    }

    @discardableResult
    static func setBufferFrameSize(_ dev: AudioDeviceID, _ frames: UInt32) -> Bool {
        set(dev, addr(kAudioDevicePropertyBufferFrameSize), frames)
    }

    /// Physical format of the first stream in a scope (bit depth / channels as the hardware sees it).
    static func physicalFormat(_ dev: AudioDeviceID, input: Bool) -> AudioStreamBasicDescription? {
        var a = addr(kAudioDevicePropertyStreams, input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(dev, &a, 0, nil, &size) == noErr, size >= 4 else { return nil }
        var ids = [AudioStreamID](repeating: 0, count: Int(size) / 4)
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &ids) == noErr, let s = ids.first else { return nil }
        return get(s, addr(kAudioStreamPropertyPhysicalFormat), AudioStreamBasicDescription())
    }

    static func hasVolumeControl(_ dev: AudioDeviceID, input: Bool) -> Bool {
        var a = addr(kAudioDevicePropertyVolumeScalar, input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput)
        return AudioObjectHasProperty(dev, &a)
    }
}
