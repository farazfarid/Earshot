// Pulse for Mac – passiver HID-Mitschnitt (nur Input-Reports lesen, nichts senden).
// Loggt zusätzlich Lautstärke/Mute-Änderungen der CoreAudio-Geräte des Adapters.
import CoreAudio
import Foundation
import IOKit.hid

let seconds = Double(CommandLine.arguments.dropFirst().first ?? "600") ?? 600
let t0 = Date()
func ts() -> String { String(format: "%8.3f", Date().timeIntervalSince(t0)) }
setvbuf(stdout, nil, _IOLBF, 0)

let mgr = IOHIDManagerCreate(kCFAllocatorDefault, 0)
IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: 0x054C, kIOHIDProductIDKey: 0x0ECC] as CFDictionary)
var last: [UInt32: [UInt8]] = [:]
IOHIDManagerRegisterInputReportWithTimeStampCallback(mgr, { _, result, _, type, reportID, report, len, _ in
    let bytes = Array(UnsafeBufferPointer(start: report, count: len))
    // Bis zum letzten Nicht-Null-Byte kürzen, damit die Zeile lesbar bleibt.
    let end = (bytes.lastIndex { $0 != 0 } ?? 0) + 1
    let hex = bytes.prefix(end).map { String(format: "%02x", $0) }.joined(separator: " ")
    print("\(ts()) HID in id=0x\(String(reportID, radix: 16)) len=\(len): \(hex)")
}, nil)
IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
let r = IOHIDManagerOpen(mgr, 0)
print("\(ts()) IOHIDManagerOpen = 0x\(String(UInt32(bitPattern: r), radix: 16))")

func addr(_ s: AudioObjectPropertySelector, _ sc: AudioObjectPropertyScope, _ e: UInt32 = 0) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: sc, mElement: e) }
var size: UInt32 = 0
var a = addr(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size)
var ids = [AudioDeviceID](repeating: 0, count: Int(size) / 4)
AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids)
for d in ids {
    var na = addr(kAudioDevicePropertyModelUID, kAudioObjectPropertyScopeGlobal); var ref: Unmanaged<CFString>?; var s = UInt32(8)
    guard AudioObjectGetPropertyData(d, &na, 0, nil, &s, &ref) == noErr, let m = ref?.takeRetainedValue() as String?, m.contains("054C:0ECC") else { continue }
    for sc in [kAudioObjectPropertyScopeInput, kAudioObjectPropertyScopeOutput] {
        for sel in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute, kAudioDevicePropertyDeviceIsAlive, kAudioDevicePropertyDataSource] {
            for el in UInt32(0)...2 {
                var pa = addr(sel, sc, el)
                guard AudioObjectHasProperty(d, &pa) else { continue }
                AudioObjectAddPropertyListenerBlock(d, &pa, .main) { _, _ in print("\(ts()) CoreAudio dev \(d) sel \(sel) scope \(sc) el \(el) changed") }
            }
        }
    }
}
// Alle CoreAudio-Controls des Adapters zusätzlich beobachten
print("\(ts()) listening for \(Int(seconds)) s …")
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { print("\(ts()) done"); exit(0) }
RunLoop.main.run()
