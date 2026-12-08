// Passive HID monitor for the adapter's vendor HID interface (IF0, usage pages 0xFF00/0xFF03).
// READ-ONLY: it never sends output or feature reports. Button/battery decoding follows once the
// protocol is documented from a Windows capture (PROTOCOL.md, phase 3).
// SPDX-License-Identifier: MIT
import Combine
import Foundation
import IOKit.hid

public final class HIDMonitor: ObservableObject {
    public struct Report: Identifiable, Equatable {
        public let id = UUID()
        public let time: Date
        public let reportID: UInt32
        public let bytes: [UInt8]
        public var hex: String {
            let end = (bytes.lastIndex { $0 != 0 } ?? 0) + 1
            return bytes.prefix(end).map { String(format: "%02x", $0) }.joined(separator: " ")
        }
    }

    @Published public private(set) var deviceCount = 0
    @Published public private(set) var reports: [Report] = []
    @Published public private(set) var openResult: IOReturn = kIOReturnSuccess

    private var manager: IOHIDManager?

    public init() {}

    public func start() {
        guard manager == nil else { return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(m, [kIOHIDVendorIDKey: 0x054C, kIOHIDProductIDKey: 0x0ECC] as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(m, { ctx, _, _, _ in
            guard let ctx else { return }
            let me = Unmanaged<HIDMonitor>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { me.deviceCount += 1 }
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { ctx, _, _, _ in
            guard let ctx else { return }
            let me = Unmanaged<HIDMonitor>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { me.deviceCount = max(0, me.deviceCount - 1) }
        }, ctx)
        IOHIDManagerRegisterInputReportWithTimeStampCallback(m, { ctx, _, _, _, reportID, report, length, _ in
            guard let ctx else { return }
            let me = Unmanaged<HIDMonitor>.fromOpaque(ctx).takeUnretainedValue()
            let r = Report(time: Date(), reportID: reportID, bytes: Array(UnsafeBufferPointer(start: report, count: length)))
            DispatchQueue.main.async {
                me.reports.append(r)
                if me.reports.count > 300 { me.reports.removeFirst(me.reports.count - 300) }
            }
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        openResult = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = m
    }

    public func stop() {
        guard let m = manager else { return }
        IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = nil
        deviceCount = 0
    }

    public func clear() { reports.removeAll() }
}
