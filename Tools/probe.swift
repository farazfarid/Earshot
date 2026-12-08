// Pulse for Mac – Probe: liest alles aus, was CoreAudio und IOKit über den PS-Link-Adapter wissen.
// Nur lesend. Aufruf: swiftc -O -o build/probe Tools/probe.swift && build/probe [Namensfilter]
import CoreAudio
import Foundation
import IOKit
import IOKit.hid

let filter = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "PlayStation"
func addr(_ s: AudioObjectPropertySelector, _ sc: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ e: UInt32 = 0) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: sc, mElement: e) }
func has(_ o: AudioObjectID, _ a: AudioObjectPropertyAddress) -> Bool { var a = a; return AudioObjectHasProperty(o, &a) }
func data(_ o: AudioObjectID, _ a: AudioObjectPropertyAddress) -> Data? {
    var a = a; var size: UInt32 = 0
    guard AudioObjectHasProperty(o, &a), AudioObjectGetPropertyDataSize(o, &a, 0, nil, &size) == noErr else { return nil }
    var d = Data(count: Int(size))
    let st = d.withUnsafeMutableBytes { AudioObjectGetPropertyData(o, &a, 0, nil, &size, $0.baseAddress!) }
    return st == noErr ? d.prefix(Int(size)) : nil
}
func val<T>(_ o: AudioObjectID, _ a: AudioObjectPropertyAddress, _ t: T.Type) -> T? { data(o, a).flatMap { $0.count >= MemoryLayout<T>.size ? $0.withUnsafeBytes { $0.loadUnaligned(as: T.self) } : nil } }
func arr<T>(_ o: AudioObjectID, _ a: AudioObjectPropertyAddress, _ t: T.Type) -> [T] { data(o, a).map { d in d.withUnsafeBytes { Array($0.bindMemory(to: T.self)) } } ?? [] }
func str(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ sc: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> String? {
    var a = addr(s, sc); var r: Unmanaged<CFString>?; var size = UInt32(MemoryLayout<CFString?>.size)
    guard AudioObjectHasProperty(o, &a), AudioObjectGetPropertyData(o, &a, 0, nil, &size, &r) == noErr else { return nil }
    return r?.takeRetainedValue() as String?
}
func fourcc(_ v: UInt32) -> String { String(bytes: [24, 16, 8, 0].map { UInt8((v >> $0) & 0xff) }, encoding: .ascii) ?? "\(v)" }
func fmt(_ f: AudioStreamBasicDescription) -> String {
    let flags = f.mFormatFlags
    let kind = flags & kAudioFormatFlagIsFloat != 0 ? "float" : (flags & kAudioFormatFlagIsSignedInteger != 0 ? "sint" : "uint")
    return "\(Int(f.mSampleRate)) Hz, \(f.mChannelsPerFrame) ch, \(f.mBitsPerChannel)-bit \(kind) (\(fourcc(f.mFormatID)), \(f.mBytesPerFrame) B/frame, flags 0x\(String(flags, radix: 16)))"
}

let sys = AudioObjectID(kAudioObjectSystemObject)
let devs = arr(sys, addr(kAudioHardwarePropertyDevices), AudioDeviceID.self)
print("=== CoreAudio ===")
for d in devs {
    let name = str(d, kAudioObjectPropertyName) ?? "?"; let uid = str(d, kAudioDevicePropertyDeviceUID) ?? "?"
    guard name.localizedCaseInsensitiveContains(filter) || uid.localizedCaseInsensitiveContains(filter) else { continue }
    print("\n## Device \(d): \(name)")
    print("UID: \(uid)\nModelUID: \(str(d, kAudioDevicePropertyModelUID) ?? "-")\nManufacturer: \(str(d, kAudioObjectPropertyManufacturer) ?? "-")")
    print("Transport: \(val(d, addr(kAudioDevicePropertyTransportType), UInt32.self).map(fourcc) ?? "-")  ClockDomain: \(val(d, addr(kAudioDevicePropertyClockDomain), UInt32.self) ?? 0)")
    print("NominalRate: \(val(d, addr(kAudioDevicePropertyNominalSampleRate), Float64.self) ?? 0)  ActualRate: \(val(d, addr(kAudioDevicePropertyActualSampleRate), Float64.self) ?? 0)")
    print("AvailableRates: \(arr(d, addr(kAudioDevicePropertyAvailableNominalSampleRates), AudioValueRange.self).map { $0.mMinimum == $0.mMaximum ? "\(Int($0.mMinimum))" : "\(Int($0.mMinimum))-\(Int($0.mMaximum))" })")
    print("BufferFrameSize: \(val(d, addr(kAudioDevicePropertyBufferFrameSize), UInt32.self) ?? 0)  Range: \(val(d, addr(kAudioDevicePropertyBufferFrameSizeRange), AudioValueRange.self).map { "\(Int($0.mMinimum))-\(Int($0.mMaximum))" } ?? "-")")
    print("Related: \(arr(d, addr(kAudioDevicePropertyRelatedDevices), AudioDeviceID.self))  IsHidden: \(val(d, addr(kAudioDevicePropertyIsHidden), UInt32.self) ?? 0)")
    for (scName, sc) in [("Input", kAudioObjectPropertyScopeInput), ("Output", kAudioObjectPropertyScopeOutput)] {
        let streams = arr(d, addr(kAudioDevicePropertyStreams, sc), AudioStreamID.self)
        guard !streams.isEmpty else { continue }
        print("-- \(scName): latency \(val(d, addr(kAudioDevicePropertyLatency, sc), UInt32.self) ?? 0), safety offset \(val(d, addr(kAudioDevicePropertySafetyOffset, sc), UInt32.self) ?? 0), preferred stereo \(arr(d, addr(kAudioDevicePropertyPreferredChannelsForStereo, sc), UInt32.self))")
        for s in streams {
            print("   Stream \(s): terminal 0x\(String(val(s, addr(kAudioStreamPropertyTerminalType), UInt32.self) ?? 0, radix: 16)), start ch \(val(s, addr(kAudioStreamPropertyStartingChannel), UInt32.self) ?? 0), latency \(val(s, addr(kAudioStreamPropertyLatency), UInt32.self) ?? 0)")
            if let f = val(s, addr(kAudioStreamPropertyPhysicalFormat), AudioStreamBasicDescription.self) { print("     physical: \(fmt(f))") }
            if let f = val(s, addr(kAudioStreamPropertyVirtualFormat), AudioStreamBasicDescription.self) { print("     virtual:  \(fmt(f))") }
            for r in arr(s, addr(kAudioStreamPropertyAvailablePhysicalFormats), AudioStreamRangedDescription.self) { print("     avail physical: \(fmt(r.mFormat)) range \(Int(r.mSampleRateRange.mMinimum))-\(Int(r.mSampleRateRange.mMaximum))") }
        }
        for el in UInt32(0)...2 {
            var parts: [String] = []
            if let v = val(d, addr(kAudioDevicePropertyVolumeScalar, sc, el), Float32.self) { parts.append("volume \(v)") }
            if let v = val(d, addr(kAudioDevicePropertyVolumeDecibels, sc, el), Float32.self) { parts.append("\(v) dB") }
            if let r = val(d, addr(kAudioDevicePropertyVolumeRangeDecibels, sc, el), AudioValueRange.self) { parts.append("range \(r.mMinimum)..\(r.mMaximum) dB") }
            if let m = val(d, addr(kAudioDevicePropertyMute, sc, el), UInt32.self) { parts.append("mute \(m)") }
            if !parts.isEmpty { print("   element \(el): " + parts.joined(separator: ", ")) }
        }
        let ds = arr(d, addr(kAudioDevicePropertyDataSources, sc), UInt32.self)
        if !ds.isEmpty { print("   data sources: \(ds.map(fourcc))") }
    }
    let ctrls = arr(d, addr(kAudioObjectPropertyControlList), AudioObjectID.self)
    for c in ctrls { print("   control \(c): class \(val(c, addr(kAudioObjectPropertyClass), UInt32.self).map(fourcc) ?? "?") scope \(val(c, addr(kAudioControlPropertyScope), UInt32.self).map(fourcc) ?? "?") element \(val(c, addr(kAudioControlPropertyElement), UInt32.self) ?? 0)") }
}

print("\n=== IORegistry (USB) ===")
let task = Process(); task.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
task.arguments = ["-r", "-c", "IOUSBHostDevice", "-l", "-w0", "-d", "3"]
let pipe = Pipe(); task.standardOutput = pipe; try? task.run()
let io = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
task.waitUntilExit()
var block: [String] = []; var keep = false
for line in io.split(separator: "\n", omittingEmptySubsequences: false) {
    if line.contains("+-o ") && !line.contains("|   |") { if keep { print(block.joined(separator: "\n")) }; block = []; keep = false }
    block.append(String(line)); if line.contains("\"idVendor\" = 1356") { keep = true }
}
if keep { print(block.joined(separator: "\n")) }

print("\n=== HID (Vendor 0x054C) ===")
let mgr = IOHIDManagerCreate(kCFAllocatorDefault, 0)
IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: 0x054C] as CFDictionary)
let set = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> ?? []
for dev in set {
    func p(_ k: String) -> Any? { IOHIDDeviceGetProperty(dev, k as CFString) }
    print("HID: \(p(kIOHIDProductKey) ?? "?") vid 0x\(String(p(kIOHIDVendorIDKey) as? Int ?? 0, radix: 16)) pid 0x\(String(p(kIOHIDProductIDKey) as? Int ?? 0, radix: 16)) usagePage 0x\(String(p(kIOHIDPrimaryUsagePageKey) as? Int ?? 0, radix: 16)) usage 0x\(String(p(kIOHIDPrimaryUsageKey) as? Int ?? 0, radix: 16)) transport \(p(kIOHIDTransportKey) ?? "?") maxIn \(p(kIOHIDMaxInputReportSizeKey) ?? 0) maxOut \(p(kIOHIDMaxOutputReportSizeKey) ?? 0) maxFeature \(p(kIOHIDMaxFeatureReportSizeKey) ?? 0)")
    if let pairs = p(kIOHIDDeviceUsagePairsKey) as? [[String: Int]] { print("  usage pairs: \(pairs.map { "0x\(String($0[kIOHIDDeviceUsagePageKey] ?? 0, radix: 16))/0x\(String($0[kIOHIDDeviceUsageKey] ?? 0, radix: 16))" })") }
    if let desc = p(kIOHIDReportDescriptorKey) as? Data { print("  report descriptor (\(desc.count) B): \(desc.map { String(format: "%02x", $0) }.joined(separator: " "))") }
}
