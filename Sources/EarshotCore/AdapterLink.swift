// Talks to the adapter's control channel (CDC data interface, /dev/cu.usbmodem*) as the Windows driver does:
// startup, accept the headset, answer its audio offer, then read and write headset properties
// (battery, mic mute, volume, sidetone, EQ). Protocol in LinkProtocol.swift and PROTOCOL.md.
//
// Important: once the startup is sent, the adapter expects a host for every headset connection. Sending
// only part of the sequence silences the headset until the adapter is replugged, so the sequence is
// always sent whole and every step is logged.
// SPDX-License-Identifier: MIT
import Combine
import Foundation
import IOKit
import IOKit.serial

public final class AdapterLink: ObservableObject {
    public enum Phase: Equatable {
        case off              // disabled in settings
        case noAdapter        // no control port found
        case starting         // port open, startup sent
        case waitingForHeadset
        case connecting
        case ready
        case failed(String)
    }

    public struct Headset: Equatable {
        public var name: String?
        public var battery: Int?
        public var micMuted: Bool?
        public var volume: Int?          // 0…15
        public var sidetone: Int?        // 0…15
        public var eqPreset: Int?        // 0 Standard, 1 Bass Boost, 2 Shooter, 3…5 custom
        public var eqGains: [Int: [Int]] = [:]
        public var eqNames: [Int: String] = [:]
        public init() {}
    }

    @Published public private(set) var phase: Phase = .noAdapter
    @Published public private(set) var headset = Headset()
    @Published public private(set) var adapterModel: String?
    /// Fires on the main queue when the headset's own mute button changes the mic mute.
    public let micMuteFromHeadset = PassthroughSubject<Bool, Never>()

    /// Called on the link queue with every frame sent (">") and received ("<"), decoded, as hex.
    public var trace: ((String) -> Void)?

    public var enabled = true { didSet { if enabled != oldValue { enabled ? rescan() : close(to: .off) } } }

    public static let adapterProducts: [Int: String] = [0x0ECC: "0ECC", 0x0FA3: "0FA3"]
    public static let customPresets: ClosedRange<Int> = 3...5

    private let q = DispatchQueue(label: "earshot.link")
    private var fd: Int32 = -1
    private var reader: DispatchSourceRead?
    private var rx: [UInt8] = []
    private var ids: LinkIDs?
    private var path: String?
    private var acceptedHeadset = false
    private var offer: [UInt8]?
    private var batteryTimer: DispatchSourceTimer?
    private var notifyPort: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []

    public init() {}

    deinit { close(to: .noAdapter); stopWatching() }

    // MARK: discovery

    /// Watches for serial ports appearing/disappearing and connects to the adapter's.
    public func start() {
        watch()
        rescan()
    }

    public func stop() { close(to: .noAdapter); stopWatching() }

    private func watch() {
        guard notifyPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var it: io_iterator_t = 0
            let cb: IOServiceMatchingCallback = { ctx, it in
                while case let s = IOIteratorNext(it), s != 0 { IOObjectRelease(s) }
                guard let ctx else { return }
                let me = Unmanaged<AdapterLink>.fromOpaque(ctx).takeUnretainedValue()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { me.rescan() }
            }
            if IOServiceAddMatchingNotification(port, type, IOServiceMatching(kIOSerialBSDServiceValue), cb, ctx, &it) == KERN_SUCCESS {
                while case let s = IOIteratorNext(it), s != 0 { IOObjectRelease(s) }   // arm
                iterators.append(it)
            }
        }
    }

    private func stopWatching() {
        iterators.forEach { IOObjectRelease($0) }; iterators = []
        if let p = notifyPort { IONotificationPortDestroy(p) }; notifyPort = nil
    }

    struct Found { let path: String; let serial: String; let product: Int }

    static func findAdapterPort() -> Found? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOSerialBSDServiceValue), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            func prop(_ key: String, parents: Bool) -> Any? {
                let opts = parents ? IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents) : 0
                return IORegistryEntrySearchCFProperty(s, kIOServicePlane, key as CFString, kCFAllocatorDefault, opts)
            }
            guard let vid = prop("idVendor", parents: true) as? Int, vid == 0x054C,
                  let pid = prop("idProduct", parents: true) as? Int, adapterProducts[pid] != nil,
                  let path = prop(kIOCalloutDeviceKey, parents: false) as? String,
                  let serial = prop("USB Serial Number", parents: true) as? String else { continue }
            return Found(path: path, serial: serial, product: pid)
        }
        return nil
    }

    public func rescan() {
        guard enabled else { return }
        let found = Self.findAdapterPort()
        q.async { [weak self] in
            guard let self else { return }
            if let found {
                if self.fd >= 0 && self.path == found.path { return }
                self.open(found)
            } else if self.fd >= 0 {
                self.closeOnQueue(to: .noAdapter)
            } else {
                self.publish(phase: .noAdapter)
            }
        }
    }

    // MARK: host id

    /// 4 random non-zero bytes, created once per Mac (see PROTOCOL.md: the host id is free).
    static func hostID() -> [UInt8] {
        let key = "linkHostID"
        if let saved = UserDefaults.standard.data(forKey: key), saved.count == 4, !saved.contains(0) { return Array(saved) }
        var b = [UInt8](repeating: 0, count: 4)
        repeat { b = (0..<4).map { _ in UInt8.random(in: 1...255) } } while b.contains(0)
        UserDefaults.standard.set(Data(b), forKey: key)
        return b
    }

    // MARK: port I/O (queue q)

    private func open(_ found: Found) {
        closeOnQueue(to: .noAdapter)
        guard let ids = LinkIDs(serialNumber: found.serial, host: Self.hostID()) else {
            Log.info("link: unexpected adapter serial format, not starting")
            publish(phase: .failed("serial")); return
        }
        let f = Darwin.open(found.path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard f >= 0 else { Log.info("link: cannot open \(found.path) (\(errno))"); publish(phase: .failed("open")); return }
        var t = termios()
        tcgetattr(f, &t); cfmakeraw(&t); t.c_cflag |= tcflag_t(CLOCAL | CREAD)
        tcsetattr(f, TCSANOW, &t)
        tcflush(f, TCIOFLUSH)
        fd = f; path = found.path; self.ids = ids; rx = []; acceptedHeadset = false; offer = nil
        DispatchQueue.main.async { self.adapterModel = Self.adapterProducts[found.product]; self.headset = Headset() }
        let src = DispatchSource.makeReadSource(fileDescriptor: f, queue: q)
        src.setEventHandler { [weak self] in self?.readAvailable() }
        src.resume()
        reader = src
        Log.info("link: opened \(found.path), adapter \(Self.adapterProducts[found.product] ?? "?"), sending startup")
        publish(phase: .starting)
        sendAll(LinkFrames.startup(ids), gap: 0.06)
    }

    private func closeOnQueue(to phase: Phase) {
        batteryTimer?.cancel(); batteryTimer = nil
        reader?.cancel(); reader = nil
        if fd >= 0 { Darwin.close(fd); fd = -1 }
        path = nil; acceptedHeadset = false; offer = nil
        publish(phase: phase)
        DispatchQueue.main.async { self.headset = Headset(); if phase == .noAdapter || phase == .off { self.adapterModel = nil } }
    }

    private func close(to phase: Phase) { q.sync { closeOnQueue(to: phase) } }

    private func send(_ message: [UInt8]) {
        guard fd >= 0 else { return }
        trace?("> " + message.map { String(format: "%02x", $0) }.joined(separator: " "))
        let bytes = COBS.frame(message)
        let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        if n != bytes.count { Log.info("link: write failed (\(n), errno \(errno))") }
    }

    /// Sends messages in order with a small gap, like the Windows driver.
    private func sendAll(_ messages: [[UInt8]], gap: Double) {
        for (i, m) in messages.enumerated() {
            q.asyncAfter(deadline: .now() + gap * Double(i)) { [weak self] in self?.send(m) }
        }
    }

    private func readAvailable() {
        var buf = [UInt8](repeating: 0, count: 4096)
        let n = buf.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
        if n <= 0 {
            if n == 0 || (errno != EAGAIN && errno != EINTR) {
                Log.info("link: port closed (\(n), errno \(errno))")
                closeOnQueue(to: .noAdapter)
            }
            return
        }
        rx += buf[0..<n]
        while let z = rx.firstIndex(of: 0) {
            let frame = Array(rx[..<z]); rx.removeSubrange(...z)
            guard !frame.isEmpty, let d = COBS.decode(frame) else { continue }
            trace?("< " + d.map { String(format: "%02x", $0) }.joined(separator: " "))
            handle(LinkMessage.parse(d))
        }
        if rx.count > 65536 { rx = [] }
    }

    // MARK: protocol (queue q)

    private func handle(_ m: LinkMessage) {
        guard let ids else { return }
        switch m {
        case .helloReply:
            break
        case .status(let type, let payload):
            switch type {
            case 0x00:
                send(LinkFrames.ackStatus(0x00))
                publish(phase: .waitingForHeadset)
            case 0x01:
                send(LinkFrames.ackStatus(0x01))
                if !acceptedHeadset, payload.count >= 4 {
                    acceptedHeadset = true
                    Log.info("link: headset announced, accepting")
                    publish(phase: .connecting)
                    sendAll(LinkFrames.acceptHeadset(ids, address: Array(payload[0..<4])), gap: 0.05)
                }
            case 0x06:
                send(LinkFrames.ackStatus(0x06))
                Log.info("link: headset switched off")
                acceptedHeadset = false; offer = nil
                batteryTimer?.cancel(); batteryTimer = nil
                DispatchQueue.main.async { self.headset = Headset() }
                publish(phase: .waitingForHeadset)
            case 0x08:
                send(LinkFrames.ackStatus(0x08))
                Log.info("link: headset ready")
                publish(phase: .ready)
                readAll()
                startBatteryTimer()
            default:
                Log.info("link: unknown status 10 \(String(format: "%02x", type)), not answered")
            }
        case .headsetOffer(let d):
            offer = d
            sendAll(LinkFrames.headsetConnected(ids), gap: 0.05)
        case .headsetOfferTail(let tail):
            if let offer, let cfg = LinkFrames.audioConfig(offer: offer, tail: tail) {
                q.asyncAfter(deadline: .now() + 0.16) { [weak self] in self?.send(cfg) }
            } else {
                Log.info("link: unexpected audio offer, headset audio may stay off until replug")
                publish(phase: .failed("offer"))
            }
        case .property(let prop, let group, let data):
            send(LinkFrames.ackProperty)
            if group == 0xfe { apply(prop: prop, data: data) }
        case .accepted, .other:
            break
        }
    }

    private func readAll() {
        var reads: [[UInt8]] = [Prop.name, Prop.battery, Prop.micMute, Prop.volume, Prop.sidetone].map(LinkFrames.read)
        reads.append(LinkFrames.readEQSelection)
        for p in 0...5 { reads.append(LinkFrames.readEQGains(UInt8(p))) }
        for p in 0...5 { reads.append(LinkFrames.readEQName(UInt8(p))) }
        sendAll(reads, gap: 0.04)
    }

    private func startBatteryTimer() {
        batteryTimer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + 60, repeating: 60)
        t.setEventHandler { [weak self] in self?.send(LinkFrames.read(Prop.battery)) }
        t.resume()
        batteryTimer = t
    }

    private func apply(prop: UInt8, data: [UInt8]) {
        DispatchQueue.main.async { [self] in
            var h = headset
            switch prop {
            case Prop.name:
                if data.count > 2 { h.name = String(decoding: data.dropFirst().prefix { $0 != 0 }, as: UTF8.self) }
            case Prop.battery:
                if let b = data.first { h.battery = Int(b) }
            case Prop.micMute:
                if let v = data.first {
                    let muted = v & 1 == 1
                    let changed = h.micMuted != muted     // also the first report: Earshot follows the headset
                    h.micMuted = muted
                    if changed { headset = h; micMuteFromHeadset.send(muted); return }
                }
            case Prop.volume:
                if let v = data.first { h.volume = Int(v) }
            case Prop.sidetone:
                if let v = data.first { h.sidetone = Int(v) }
            case Prop.eq:
                guard data.count >= 2 else { break }
                let idx = Int(data[1])
                switch data[0] {
                case 0x00: h.eqPreset = idx
                case 0x01 where data.count >= 5: h.eqGains[idx] = EQGains.unpack(Array(data[2..<5]))
                case 0x02 where data.count > 3: h.eqNames[idx] = String(decoding: data.dropFirst(3).prefix { $0 != 0 }, as: UTF8.self)
                default: break
                }
            default: break
            }
            headset = h
        }
    }

    private func publish(phase p: Phase) { DispatchQueue.main.async { if self.phase != p { self.phase = p } } }

    /// Example state for screenshots (`--snapshot`); never used with a real adapter.
    public func loadDemo() {
        phase = .ready; adapterModel = "0FA3"
        var h = Headset()
        h.name = "PULSE Elite"; h.battery = 72; h.micMuted = false; h.volume = 9; h.sidetone = 5; h.eqPreset = 3
        h.eqGains = [0: [0, 0, 0, 0, 0], 1: [3, 2, 0, 0, 0], 2: [-1, 0, 2, 3, 0], 3: [2, 1, 0, 1, 2], 4: [0, 0, 0, 0, 0], 5: [0, 0, 0, 0, 0]]
        h.eqNames = [0: "Standard", 1: "Bass Boost", 2: "Shooter", 3: "Audio Mode 1", 4: "Audio Mode 2", 5: "Audio Mode 3"]
        headset = h
    }

    // MARK: commands (any thread)

    private func command(_ m: [UInt8]) { q.async { [weak self] in if self?.phaseIsReady == true { self?.send(m) } } }
    private var phaseIsReady: Bool { fd >= 0 && acceptedHeadset }

    public func setMicMuted(_ on: Bool) { command(LinkFrames.setMicMuted(on)) }
    public func setVolume(_ v: Int) { command(LinkFrames.setVolume(v)) }
    public func setSidetone(_ v: Int) { command(LinkFrames.setSidetone(v)) }
    /// The headset does not report a preset change, so the new selection is shown right away.
    public func selectEQ(_ preset: Int) {
        guard (0...5).contains(preset) else { return }
        command(LinkFrames.selectEQ(UInt8(preset)))
        DispatchQueue.main.async { if self.phase == .ready { self.headset.eqPreset = preset } }
    }
    public func setEQGains(preset: Int, _ gains: [Int]) {
        guard Self.customPresets.contains(preset) else { return }
        command(LinkFrames.setEQGains(UInt8(preset), gains))
        DispatchQueue.main.async { self.headset.eqGains[preset] = gains.map { max(-6, min(6, $0)) } }
    }
}
