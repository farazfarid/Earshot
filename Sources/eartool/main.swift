// eartool – command line companion for Earshot.
//   eartool process <in.wav> <out.wav> [--preset party|calls|neutral|streaming] [--bypass]
//   eartool presets
//   eartool devices                  list CoreAudio devices (incl. hidden Earshot bridges)
//   eartool loopback                 test the installed driver: tone in → tone out on both pairs
//   eartool link [sidetone N|volume N|eq N|mute 0/1 ...] [--wait S]
//                                    talk to the adapter like Earshot (quit Earshot first), print the traffic
// SPDX-License-Identifier: MIT
import CoreAudio
import Foundation
import EarshotCore

func die(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(1) }
var args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else { die("usage: eartool process <in.wav> <out.wav> [--preset id] [--bypass] | presets") }
args.removeFirst()

switch cmd {
case "link":
    let link = AdapterLink()
    let t0 = Date()
    link.trace = { line in
        if line.hasPrefix("< 30 01 00") || line.hasPrefix("> 30 01") { return }   // keep-alive acks
        print(String(format: "%7.3f ", Date().timeIntervalSince(t0)) + line)
    }
    var wait = 3.0
    if let i = args.firstIndex(of: "--wait"), i + 1 < args.count { wait = Double(args[i + 1]) ?? 3; args.removeSubrange(i...(i + 1)) }
    var steps: [(String, Int)] = []
    var i = 0
    while i + 1 < args.count, let v = Int(args[i + 1]) { steps.append((args[i], v)); i += 2 }
    link.start()
    let deadline = Date().addingTimeInterval(20)
    while link.phase != .ready && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    guard link.phase == .ready else { die("headset not ready (\(link.phase))") }
    RunLoop.main.run(until: Date().addingTimeInterval(2))
    let h = link.headset
    print("headset: \(h.name ?? "?") battery \(h.battery ?? -1) % mute \(String(describing: h.micMuted)) vol \(h.volume ?? -1) sidetone \(h.sidetone ?? -1) eq \(h.eqPreset ?? -1)")
    for (what, v) in steps {
        print("--- \(what) \(v)")
        switch what {
        case "sidetone": link.setSidetone(v)
        case "volume": link.setVolume(v)
        case "eq": link.selectEQ(v)
        case "mute": link.setMicMuted(v != 0)
        default: die("unknown step \(what)")
        }
        RunLoop.main.run(until: Date().addingTimeInterval(wait))
    }
    let e = link.headset
    print("after: mute \(String(describing: e.micMuted)) vol \(e.volume ?? -1) sidetone \(e.sidetone ?? -1) eq \(e.eqPreset ?? -1)")
case "presets":
    for p in MicPresets.all { print(p.id) }
case "process":
    guard args.count >= 2 else { die("usage: eartool process <in.wav> <out.wav> [--preset id] [--bypass]") }
    let inURL = URL(fileURLWithPath: args[0]), outURL = URL(fileURLWithPath: args[1])
    var settings = MicPresets.calls
    if let i = args.firstIndex(of: "--preset"), i + 1 < args.count {
        guard let p = MicPresets.all.first(where: { $0.id == args[i + 1] }) else { die("unknown preset \(args[i + 1])") }
        settings = p.settings
    }
    if let i = args.firstIndex(of: "--set"), i + 1 < args.count {
        // Overrides as JSON, e.g. --set '{"nsOn":false}'
        var dict = (try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings))) as! [String: Any]
        let over = try JSONSerialization.jsonObject(with: args[i + 1].data(using: .utf8)!) as! [String: Any]
        dict.merge(over) { $1 }
        settings = try JSONDecoder().decode(MicSettings.self, from: JSONSerialization.data(withJSONObject: dict))
    }
    let bypass = args.contains("--bypass")
    guard RNNoiseModel.shared.isAvailable || !settings.nsOn else { die("RNNoise weights not found (set EARSHOT_RNNOISE_WEIGHTS)") }
    let a = try WAV.read(inURL)
    let t0 = Date()
    let y = Offline.processMic(a.mono, rate: a.sampleRate, settings: settings, bypass: bypass)
    let dt = Date().timeIntervalSince(t0)
    try WAV.write(WAVAudio(sampleRate: a.sampleRate, channels: [y]), to: outURL)
    print(String(format: "%@: %.1f s audio in %.2f s (%.0fx real time)", outURL.lastPathComponent, Double(a.frames) / a.sampleRate, dt, Double(a.frames) / a.sampleRate / dt))
case "devices":
    for d in AudioHW.deviceIDs() {
        let io = "\(AudioHW.channelCount(d, input: true))in/\(AudioHW.channelCount(d, input: false))out"
        print("\(d)\t\(AudioHW.name(d) ?? "?")\t\(AudioHW.uid(d) ?? "?")\t\(io)\t\(Int(AudioHW.nominalSampleRate(d) ?? 0)) Hz")
    }
case "loopback":
    let pairs = [("com.farazfarid.earshot.output", "com.farazfarid.earshot.output.bridge", "headphones (Earshot → Bridge Out)"),
                 ("com.farazfarid.earshot.mic.bridge", "com.farazfarid.earshot.mic", "mic (Mic Bridge → Earshot Mic)")]
    var failed = false
    for (wUID, rUID, label) in pairs {
        guard let w = AudioHW.device(uid: wUID), let r = AudioHW.device(uid: rUID) else { die("driver not installed (\(wUID) missing) – run scripts/install.sh") }
        let ok = loopbackTest(writer: w, reader: r)
        print(String(format: "%@: %@ – 1 kHz level %.1f dBFS (sent -12.0), purity %.1f dB", label, ok.pass ? "OK" : "FAIL", ok.levelDB, ok.purityDB))
        failed = failed || !ok.pass
    }
    exit(failed ? 1 : 0)
default:
    die("unknown command \(cmd)")
}

/// Plays a −12 dBFS 1 kHz sine into `writer` for 1.5 s while recording `reader`, then checks the capture.
func loopbackTest(writer: AudioDeviceID, reader: AudioDeviceID) -> (pass: Bool, levelDB: Double, purityDB: Double) {
    let rate = AudioHW.nominalSampleRate(writer) ?? 48000
    let amp: Float = 0.2512 // −12 dBFS
    let lock = NSLock()
    var phase = 0.0, captured: [Float] = []
    captured.reserveCapacity(Int(rate * 2))
    var wProc: AudioDeviceIOProcID?, rProc: AudioDeviceIOProcID?
    // Unity volume / unmuted on both ends so the level check is meaningful.
    // The previous values are restored afterwards.
    let ends = [(writer, false), (reader, true)]
    let saved = ends.map { (AudioHW.volume($0.0, input: $0.1), AudioHW.isMuted($0.0, input: $0.1)) }
    for (d, input) in ends { AudioHW.setMuted(d, input: input, false); AudioHW.setVolume(d, input: input, 1) }
    defer { for (i, (d, input)) in ends.enumerated() { if let v = saved[i].0 { AudioHW.setVolume(d, input: input, v) }; AudioHW.setMuted(d, input: input, saved[i].1) } }
    AudioDeviceCreateIOProcIDWithBlock(&wProc, writer, nil) { _, _, _, outList, _ in
        let abl = UnsafeMutableAudioBufferListPointer(outList)
        for b in abl {
            guard let p = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let ch = Int(b.mNumberChannels), n = Int(b.mDataByteSize) / 4 / max(ch, 1)
            var ph = phase
            for i in 0..<n {
                let v = amp * Float(sin(ph)); ph += 2 * .pi * 1000 / rate
                for c in 0..<ch { p[i * ch + c] = v }
            }
            if b.mData == abl.last?.mData { phase = ph.truncatingRemainder(dividingBy: 2 * .pi) }
        }
    }
    AudioDeviceCreateIOProcIDWithBlock(&rProc, reader, nil) { _, inList, _, _, _ in
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inList))
        guard let b = abl.first, let p = b.mData?.assumingMemoryBound(to: Float.self) else { return }
        let ch = Int(b.mNumberChannels), n = Int(b.mDataByteSize) / 4 / max(ch, 1)
        lock.lock(); for i in 0..<n { captured.append(p[i * ch]) }; lock.unlock()
    }
    guard let wp = wProc, let rp = rProc else { return (false, -200, 0) }
    AudioDeviceStart(writer, wp); AudioDeviceStart(reader, rp)
    Thread.sleep(forTimeInterval: 1.5)
    AudioDeviceStop(reader, rp); AudioDeviceStop(writer, wp)
    AudioDeviceDestroyIOProcID(reader, rp); AudioDeviceDestroyIOProcID(writer, wp)
    lock.lock(); let x = Array(captured.dropFirst(Int(rate * 0.5))); lock.unlock()   // skip start-up
    guard x.count > 4800 else { return (false, -200, 0) }
    // Goertzel at 1 kHz vs total power.
    let k = 2 * cos(2 * Double.pi * 1000 / rate)
    var s1 = 0.0, s2 = 0.0, total = 0.0
    for v in x { let s0 = Double(v) + k * s1 - s2; s2 = s1; s1 = s0; total += Double(v) * Double(v) }
    let tone = (s1 * s1 + s2 * s2 - k * s1 * s2) * 2 / Double(x.count * x.count)   // ≈ amplitude² / 2 … as mean power
    let rms = sqrt(total / Double(x.count))
    let levelDB = 20 * log10(max(rms * sqrt(2), 1e-10))
    let purityDB = 10 * log10(max(tone, 1e-20) / max(total / Double(x.count) - tone, 1e-20))
    return (abs(levelDB - (-12)) < 1 && purityDB > 40, levelDB, purityDB)
}
