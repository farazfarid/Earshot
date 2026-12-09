// Finds the adapter, runs the bridges on demand, manages default devices and applies settings.
// Device logic ported from Eolyra's Controller (MIT, github.com/dinoblack/Eolyra), extended with
// the mic chain, sidetone, rate following and settings.
// SPDX-License-Identifier: MIT
import AVFoundation
import Combine
import CoreAudio
import CEarshotDSP
import Foundation

/// UIDs published by Driver/EarshotDriver.c.
public enum VirtualUIDs {
    public static let output = "com.farazfarid.earshot.output"
    public static let outputBridge = "com.farazfarid.earshot.output.bridge"
    public static let mic = "com.farazfarid.earshot.mic"
    public static let micBridge = "com.farazfarid.earshot.mic.bridge"
    public static let prefix = "com.farazfarid.earshot."
}

/// Adapter identification: CoreAudio ModelUID "PlayStation Link Adapter:054C:0ECC" (measured 2026-12-08).
public enum AdapterMatch {
    public static let vendorProduct = "054C:0ECC"
    public static func isAdapter(_ dev: AudioDeviceID) -> Bool {
        if let m = AudioHW.modelUID(dev), m.uppercased().contains(vendorProduct) { return true }
        let name = AudioHW.name(dev) ?? "", uid = AudioHW.uid(dev) ?? ""
        return name.contains("PlayStation Link") || uid.contains("PlayStation Link")
    }
}

public struct AdapterInfo: Equatable {
    public var outName = "", inName = ""
    public var outRate: Double = 0, inRate: Double = 0
    public var outRates: [Double] = [], inRates: [Double] = []
    public var outBits: UInt32 = 0, inBits: UInt32 = 0
    public var outChannels = 0, inChannels = 0
}

public final class HeadsetController: ObservableObject {
    public struct State: Equatable {
        public var adapterOut: AudioDeviceID?, adapterIn: AudioDeviceID?
        public var adapterOutUID: String?, adapterInUID: String?
        public var virtualOut: AudioDeviceID?, virtualMic: AudioDeviceID?
        public var connected: Bool { adapterOut != nil || adapterIn != nil }
        public var driverInstalled: Bool { virtualOut != nil && virtualMic != nil }
    }

    // MARK: published state (main thread)
    @Published public private(set) var state = State()
    @Published public private(set) var adapterInfo = AdapterInfo()
    @Published public private(set) var outputRunning = false
    @Published public private(set) var micRunning = false
    @Published public private(set) var lastError: String?
    @Published public private(set) var headphoneVolume: Float = 0.5
    @Published public private(set) var headphoneMuted = false
    @Published public private(set) var micVolume: Float = 1
    @Published public private(set) var micMuted = false
    @Published public private(set) var micPermission: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)

    @Published public var mic: MicSettings { didSet { applyMic(); store.save("mic", mic) } }
    @Published public var micBypass = false { didSet { applyMic() } }
    @Published public var headphones: HeadphoneSettings { didSet { applyOut(); store.save("headphones", headphones) } }
    @Published public var sidetone: SidetoneSettings { didSet { applySidetone(); store.save("sidetone", sidetone) } }
    @Published public var general: GeneralSettings { didSet { store.save("general", general); generalChanged(oldValue) } }

    /// Set while a UI shows mic meters; keeps the mic path running even if no app records.
    public var meterClients = 0 { didSet { if oldValue != meterClients { reconcile() } } }

    public let engine: OpaquePointer
    /// Control channel of the adapter: battery, hardware mic mute, volume, sidetone and EQ of the headset.
    public let link = AdapterLink()
    private var linkSubs: Set<AnyCancellable> = []
    private let outBridge: Bridge
    private let micBridge: Bridge
    private let store = SettingsStore()
    private let defaults = UserDefaults.standard
    private var listeners: [AudioHW.Listener] = []
    private var deviceListeners: [AudioHW.Listener] = []
    private var voiceTimer: Timer?
    private var configuredRates: (out: Double, mic: Double) = (0, 0)

    public init() {
        let model = RNNoiseModel.shared
        engine = es_engine_create(model.pointer, model.length)
        let ctx = UnsafeMutableRawPointer(engine)
        outBridge = Bridge(label: "headphones", ioproc: es_out_ioproc, context: ctx)
        micBridge = Bridge(label: "mic", ioproc: es_mic_ioproc, context: ctx)
        mic = store.load("mic", MicPresets.calls)
        headphones = store.load("headphones", HeadphoneSettings())
        sidetone = store.load("sidetone", SidetoneSettings())
        general = store.load("general", GeneralSettings())
        if !model.isAvailable { Log.info("RNNoise weights missing: noise suppression disabled") }
    }

    deinit {
        outBridge.stop(); micBridge.stop()
        es_engine_destroy(engine)
    }

    public var noiseSuppressionAvailable: Bool { RNNoiseModel.shared.isAvailable }

    // MARK: lifecycle

    /// `headsetLink: false` keeps the adapter's control channel closed (snapshot mode, tests).
    public func start(headsetLink: Bool = true) {
        applyMic(); applyOut(); applySidetone()
        if let v = defaults.object(forKey: "voiceDB") as? Float { es_mic_set_voice_level(es_engine_mic(engine), v) }
        let sys = AudioHW.system
        listeners = [
            .init(sys, AudioHW.addr(kAudioHardwarePropertyDevices)) { [weak self] in self?.refresh() },
            .init(sys, AudioHW.addr(kAudioHardwarePropertyDefaultOutputDevice)) { [weak self] in self?.rememberDefaults() },
            .init(sys, AudioHW.addr(kAudioHardwarePropertyDefaultInputDevice)) { [weak self] in self?.rememberDefaults() },
        ]
        rememberDefaults()
        refresh(initial: true)
        voiceTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.saveVoiceLevel() }
        requestMicPermission()
        // The headset's mute button mutes Earshot's mic too (menu bar icon, apps), and the other way round.
        link.micMuteFromHeadset.sink { [weak self] m in
            guard let self, m != self.micMuted else { return }
            self.setMicMuted(m)
        }.store(in: &linkSubs)
        guard headsetLink else { link.enabled = false; return }
        link.enabled = UserDefaults.standard.object(forKey: "headsetControl") as? Bool ?? true
        link.start()
    }

    public func shutdown() {
        link.stop()
        saveVoiceLevel()
        outBridge.stop(); micBridge.stop()
        // Without the bridge the virtual devices are silent: hand the audio back to the adapter.
        restoreRealDefaults(preferAdapter: true)
    }

    /// After sleep/wake or a coreaudiod restart the aggregates may be dead: rebuild everything.
    public func restartBridges() {
        outBridge.stop(); micBridge.stop()
        outputRunning = false; micRunning = false
        refresh(initial: false)
    }

    public func requestMicPermission() {
        micPermission = AVCaptureDevice.authorizationStatus(for: .audio)
        guard micPermission == .notDetermined else { return }
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            DispatchQueue.main.async {
                self.micPermission = AVCaptureDevice.authorizationStatus(for: .audio)
                self.reconcile()
            }
        }
    }

    // MARK: discovery

    private func scan() -> State {
        var s = State()
        for id in AudioHW.deviceIDs() {
            guard let uid = AudioHW.uid(id) else { continue }
            if uid == VirtualUIDs.output { s.virtualOut = id; continue }
            if uid == VirtualUIDs.mic { s.virtualMic = id; continue }
            guard AdapterMatch.isAdapter(id) else { continue }
            if AudioHW.channelCount(id, input: false) > 0 { s.adapterOut = id; s.adapterOutUID = uid }
            if AudioHW.channelCount(id, input: true) > 0 { s.adapterIn = id; s.adapterInUID = uid }
        }
        return s
    }

    private func readAdapterInfo() {
        var i = AdapterInfo()
        if let d = state.adapterOut {
            i.outName = AudioHW.name(d) ?? ""; i.outRate = AudioHW.nominalSampleRate(d) ?? 0
            i.outRates = AudioHW.availableSampleRates(d); i.outChannels = AudioHW.channelCount(d, input: false)
            i.outBits = AudioHW.physicalFormat(d, input: false)?.mBitsPerChannel ?? 0
        }
        if let d = state.adapterIn {
            i.inName = AudioHW.name(d) ?? ""; i.inRate = AudioHW.nominalSampleRate(d) ?? 0
            i.inRates = AudioHW.availableSampleRates(d); i.inChannels = AudioHW.channelCount(d, input: true)
            i.inBits = AudioHW.physicalFormat(d, input: true)?.mBitsPerChannel ?? 0
        }
        adapterInfo = i
    }

    private func refresh(initial: Bool = false) {
        let old = state
        state = scan()
        if state != old || initial {
            Log.info("devices: adapter \(state.connected ? "connected" : "not connected"), driver \(state.driverInstalled ? "installed" : "missing")")
            deviceListeners = []
            for dev in [state.virtualOut, state.virtualMic].compactMap({ $0 }) {
                deviceListeners.append(.init(dev, AudioHW.addr(kAudioDevicePropertyDeviceIsRunningSomewhere)) { [weak self] in self?.reconcile() })
            }
            if let out = state.virtualOut {
                deviceListeners.append(.init(out, AudioHW.addr(kAudioDevicePropertyNominalSampleRate)) { [weak self] in self?.virtualRateChanged() })
                for sel in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
                    deviceListeners.append(.init(out, AudioHW.addr(sel, kAudioObjectPropertyScopeOutput)) { [weak self] in self?.readLevels() })
                }
            }
            if let m = state.virtualMic {
                for sel in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
                    deviceListeners.append(.init(m, AudioHW.addr(sel, kAudioObjectPropertyScopeInput)) { [weak self] in self?.readLevels() })
                }
            }
            readLevels()
            readAdapterInfo()
            if state.connected && (!old.connected || initial) && state.driverInstalled && general.autoSwitchDefault {
                useVirtualAsDefault()
                // On plug-in macOS sometimes picks the adapter right after us: apply again.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self, self.state.connected, self.general.autoSwitchDefault else { return }
                    let out = AudioHW.defaultDevice(.output), inp = AudioHW.defaultDevice(.input)
                    if out == self.state.adapterOut || inp == self.state.adapterIn { self.useVirtualAsDefault() }
                }
            }
            if !state.connected && (old.connected || initial) {
                // Unplugged (or started without the adapter): without a bridge there is no sound.
                restoreRealDefaults(preferAdapter: false)
            }
        }
        reconcile()
    }

    // MARK: bridges

    private var wantOutput: Bool {
        guard state.adapterOutUID != nil, state.driverInstalled else { return false }
        let inUse = state.virtualOut.map(AudioHW.isRunningSomewhere) ?? false
        return inUse || (sidetone.enabled && wantMic)
    }

    private var wantMic: Bool {
        guard state.adapterInUID != nil, state.driverInstalled, micPermission == .authorized || micPermission == .notDetermined else { return false }
        let inUse = state.virtualMic.map(AudioHW.isRunningSomewhere) ?? false
        return inUse || sidetone.enabled || meterClients > 0 || general.keepMicWarm || recording != nil
    }

    /// Starts/stops each bridge so it only runs while something needs it.
    public func reconcile() {
        let wm = wantMic, wo = wantOutput
        let outRate = state.virtualOut.flatMap(AudioHW.nominalSampleRate) ?? 48000
        let micRate = 48000.0
        // Rate change while running: both IOProcs must stop before the engine is reconfigured.
        if configuredRates != (outRate, micRate) {
            if outBridge.isRunning || micBridge.isRunning { outBridge.stop(); micBridge.stop() }
            es_engine_configure(engine, outRate, micRate)
            configuredRates = (outRate, micRate)
            applyMic(); applyOut(); applySidetone()
        }
        lastError = nil
        let frames: UInt32 = general.lowLatency ? 128 : 512
        if wm, let uid = state.adapterInUID, !micBridge.isRunning {
            if let dev = state.adapterIn, AudioHW.nominalSampleRate(dev) != micRate { AudioHW.setNominalSampleRate(dev, micRate) }
            if let v = AudioHW.device(uid: VirtualUIDs.micBridge), AudioHW.nominalSampleRate(v) != micRate { AudioHW.setNominalSampleRate(v, micRate) }
            do { try micBridge.start(clockUID: uid, virtualUID: VirtualUIDs.micBridge, bufferFrames: frames) }
            catch { lastError = "Mic: \(error)"; Log.info(lastError!) }
        } else if !wm && micBridge.isRunning { micBridge.stop() }
        if wo, let uid = state.adapterOutUID, !outBridge.isRunning {
            if let dev = state.adapterOut, AudioHW.nominalSampleRate(dev) != outRate { AudioHW.setNominalSampleRate(dev, outRate) }
            if let v = AudioHW.device(uid: VirtualUIDs.outputBridge), AudioHW.nominalSampleRate(v) != outRate { AudioHW.setNominalSampleRate(v, outRate) }
            do { try outBridge.start(clockUID: uid, virtualUID: VirtualUIDs.outputBridge, bufferFrames: frames) }
            catch { lastError = "Headphones: \(error)"; Log.info(lastError!) }
        } else if !wo && outBridge.isRunning { outBridge.stop() }
        outputRunning = outBridge.isRunning
        micRunning = micBridge.isRunning
    }

    private func virtualRateChanged() {
        Log.info("virtual output rate changed to \(state.virtualOut.flatMap(AudioHW.nominalSampleRate) ?? 0) Hz")
        reconcile()
        readAdapterInfo()
    }

    private func generalChanged(_ old: GeneralSettings) {
        if old.lowLatency != general.lowLatency { outBridge.stop(); micBridge.stop() }
        reconcile()
    }

    // MARK: settings → engine

    private func applyMic() {
        var p = mic.cParams(bypass: micBypass)
        if !RNNoiseModel.shared.isAvailable { p.nsOn = 0 }
        es_mic_set_params(es_engine_mic(engine), &p)
    }

    private func applyOut() {
        var p = headphones.cParams(sidetone: sidetone)
        es_out_set_params(es_engine_out(engine), &p)
    }

    private func applySidetone() {
        es_engine_set_sidetone_source(engine, sidetone.processed ? ES_SIDETONE_PROCESSED : ES_SIDETONE_DIRECT)
        es_engine_set_sidetone_enabled(engine, sidetone.enabled ? 1 : 0)
        applyOut()
        reconcile()
    }

    private func saveVoiceLevel() {
        guard micRunning else { return }
        let m = micMeters()
        if m.voiceDB > -49 { defaults.set(m.voiceDB, forKey: "voiceDB") }
    }

    public func micMeters() -> es_mic_meters {
        var m = es_mic_meters(); es_mic_get_meters(es_engine_mic(engine), &m); return m
    }
    public func outMeters() -> es_out_meters {
        var m = es_out_meters(); es_out_get_meters(es_engine_out(engine), &m); return m
    }

    // MARK: volume / mute (virtual devices own them; volume keys and System Settings use them too)

    private func readLevels() {
        if let d = state.virtualOut {
            headphoneVolume = AudioHW.volume(d, input: false) ?? headphoneVolume
            headphoneMuted = AudioHW.isMuted(d, input: false)
        }
        if let d = state.virtualMic {
            micVolume = AudioHW.volume(d, input: true) ?? micVolume
            micMuted = AudioHW.isMuted(d, input: true)
            if let hw = link.headset.micMuted, hw != micMuted { link.setMicMuted(micMuted) }
        }
    }

    public func setHeadphoneVolume(_ v: Float) { if let d = state.virtualOut { AudioHW.setVolume(d, input: false, v); if v > 0, headphoneMuted { AudioHW.setMuted(d, input: false, false) } } }
    public func setHeadphoneMuted(_ m: Bool) { if let d = state.virtualOut { AudioHW.setMuted(d, input: false, m) } }
    public func setMicVolume(_ v: Float) { if let d = state.virtualMic { AudioHW.setVolume(d, input: true, v) } }
    public func setMicMuted(_ m: Bool) { if let d = state.virtualMic { AudioHW.setMuted(d, input: true, m) } }

    // MARK: default devices

    public var isDefaultOutput: Bool { state.virtualOut != nil && AudioHW.defaultDevice(.output) == state.virtualOut }
    public var isDefaultInput: Bool { state.virtualMic != nil && AudioHW.defaultDevice(.input) == state.virtualMic }

    private func isOwnOrAdapter(_ dev: AudioDeviceID) -> Bool {
        guard let uid = AudioHW.uid(dev) else { return true }
        return uid.hasPrefix(VirtualUIDs.prefix) || AdapterMatch.isAdapter(dev)
    }

    /// Remembers the last "real" device chosen, to return to it when the headset goes away.
    private func rememberDefaults() {
        if let d = AudioHW.defaultDevice(.output), !isOwnOrAdapter(d), let uid = AudioHW.uid(d) { defaults.set(uid, forKey: "fallbackOutput") }
        if let d = AudioHW.defaultDevice(.input), !isOwnOrAdapter(d), let uid = AudioHW.uid(d) { defaults.set(uid, forKey: "fallbackInput") }
        objectWillChange.send()
    }

    public func useVirtualAsDefault() {
        if let out = state.virtualOut, state.adapterOut != nil {
            AudioHW.setDefaultDevice(.output, out)
            if general.switchSystemSounds { AudioHW.setDefaultDevice(.system, out) }
        }
        if let m = state.virtualMic, state.adapterIn != nil { AudioHW.setDefaultDevice(.input, m) }
        Log.info("switched defaults to Earshot")
        objectWillChange.send()
    }

    private func restoreRealDefaults(preferAdapter: Bool) {
        func pick(ps: AudioDeviceID?, key: String, input: Bool) -> AudioDeviceID? {
            if preferAdapter, let ps { return ps }
            if let uid = defaults.string(forKey: key), let d = AudioHW.device(uid: uid) { return d }
            return AudioHW.deviceIDs().first { !isOwnOrAdapter($0) && AudioHW.channelCount($0, input: input) > 0 && !AudioHW.isHidden($0) }
        }
        if let cur = AudioHW.defaultDevice(.output), cur == state.virtualOut, let d = pick(ps: state.adapterOut, key: "fallbackOutput", input: false) {
            AudioHW.setDefaultDevice(.output, d)
        }
        if let cur = AudioHW.defaultDevice(.system), cur == state.virtualOut, let d = pick(ps: state.adapterOut, key: "fallbackOutput", input: false) {
            AudioHW.setDefaultDevice(.system, d)
        }
        if let cur = AudioHW.defaultDevice(.input), cur == state.virtualMic, let d = pick(ps: state.adapterIn, key: "fallbackInput", input: true) {
            AudioHW.setDefaultDevice(.input, d)
        }
    }

    // MARK: A/B test recording

    public final class Recording {
        public let raw: UnsafeMutablePointer<Float>, processed: UnsafeMutablePointer<Float>
        public let capacity: Int
        init(seconds: Double) {
            capacity = Int(seconds * 48000)
            raw = .allocate(capacity: capacity); raw.initialize(repeating: 0, count: capacity)
            processed = .allocate(capacity: capacity); processed.initialize(repeating: 0, count: capacity)
        }
        deinit { raw.deallocate(); processed.deallocate() }
    }
    @Published public private(set) var recording: Recording?
    @Published public private(set) var recordingProgress: Double = 0

    /// Records `seconds` of the headset mic (raw and processed, same take) and writes two WAVs.
    public func recordTest(seconds: Double = 8, completion: @escaping (Result<(URL, URL), Error>) -> Void) {
        guard recording == nil else { return }
        let r = Recording(seconds: seconds)
        recording = r
        reconcile()
        es_engine_record_start(engine, r.raw, r.processed, UInt32(r.capacity))
        let started = Date()
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let n = Int(es_engine_record_frames(self.engine))
            self.recordingProgress = Double(n) / Double(r.capacity)
            let timedOut = Date().timeIntervalSince(started) > seconds + 3
            guard n >= r.capacity || timedOut else { return }
            t.invalidate()
            es_engine_record_stop(self.engine)
            let dir = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0].appendingPathComponent("Earshot", isDirectory: true)
            let stamp = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; return f.string(from: Date()) }()
            let a = dir.appendingPathComponent("\(stamp) A raw.wav"), b = dir.appendingPathComponent("\(stamp) B processed.wav")
            do {
                guard n > 0 else { throw BridgeError.coreAudio("record (no audio from the headset mic)", -1) }
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                // The processed take lags by the chain latency; shift it so A and B line up.
                let lat = Int(es_mic_latency(es_engine_mic(self.engine)))
                let raw = Array(UnsafeBufferPointer(start: r.raw, count: n))
                var proc = Array(UnsafeBufferPointer(start: r.processed, count: n))
                if lat < n { proc = Array(proc[lat...]) + [Float](repeating: 0, count: lat) }
                try WAV.write(WAVAudio(sampleRate: 48000, channels: [raw]), to: a)
                try WAV.write(WAVAudio(sampleRate: 48000, channels: [proc]), to: b)
                completion(.success((a, b)))
            } catch { completion(.failure(error)) }
            self.recording = nil
            self.recordingProgress = 0
            self.reconcile()
        }
    }
}
