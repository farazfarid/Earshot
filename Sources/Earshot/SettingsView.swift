// Settings window: general, headphones (EQ), microphone chain, sidetone, device diagnostics, about.
// SPDX-License-Identifier: MIT
import AppKit
import CEarshotDSP
import EarshotCore
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, headset, headphones, mic, sidetone, device, about
    var id: String { rawValue }
    var title: String { L("tab.\(rawValue)") }
    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .headset: return "headphones.circle"
        case .headphones: return "headphones"
        case .mic: return "mic"
        case .sidetone: return "ear"
        case .device: return "cable.connector"
        case .about: return "info.circle"
        }
    }
}

final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var tab: SettingsTab = .general
}

struct SettingsView: View {
    @EnvironmentObject var nav: SettingsNavigation
    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: Binding(get: { nav.tab }, set: { if let t = $0 { nav.tab = t } })) { t in
                Label(t.title, systemImage: t.icon).tag(t)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 180, max: 220)
        } detail: {
            ScrollView {
                Group {
                    switch nav.tab {
                    case .general: GeneralPane()
                    case .headset: HeadsetPane()
                    case .headphones: HeadphonesPane()
                    case .mic: MicPane()
                    case .sidetone: SidetonePane()
                    case .device: DevicePane()
                    case .about: AboutPane()
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 700, minHeight: 540)
    }
}

// MARK: - General

struct GeneralPane: View {
    @EnvironmentObject var c: HeadsetController
    @EnvironmentObject var updater: Updater
    @AppStorage("updateCheck") private var updateCheck = true
    @AppStorage("updateAutoInstall") private var updateAutoInstall = true
    @State private var loginItem = LoginItem.isEnabled
    @State private var loginError: String?
    @AppStorage("muteHotkey") private var muteHotkey = true
    @AppStorage("muteSound") private var muteSound = true
    @State private var driverBusy = false
    @State private var driverMessage: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("tab.general")).font(.title2.bold())
            Toggle(L("general.autoSwitch"), isOn: $c.general.autoSwitchDefault)
            Text(L("general.autoSwitch.help")).font(.caption).foregroundStyle(.secondary)
            Toggle(L("general.systemSounds"), isOn: $c.general.switchSystemSounds)
            Toggle(L("general.launchAtLogin"), isOn: Binding(get: { loginItem }, set: { on in
                do { try LoginItem.set(on); loginError = nil } catch { loginError = error.localizedDescription }
                loginItem = LoginItem.isEnabled
            }))
            if let e = loginError { Text(e).font(.caption).foregroundStyle(.orange) }
            Divider()
            Toggle(L("general.lowLatency"), isOn: $c.general.lowLatency)
            Text(L("general.lowLatency.help")).font(.caption).foregroundStyle(.secondary)
            Toggle(L("general.keepMicWarm"), isOn: $c.general.keepMicWarm)
            Text(L("general.keepMicWarm.help")).font(.caption).foregroundStyle(.secondary)
            Divider()
            Toggle(L("general.muteHotkey", Hotkey.micMuteDisplay), isOn: $muteHotkey)
            Toggle(L("general.muteSound"), isOn: $muteSound).disabled(!muteHotkey).padding(.leading, 20)
            Divider()
            Text(L("driver.title")).font(.headline)
            HStack {
                Text(c.state.driverInstalled
                     ? L("driver.status.installed", DriverInstaller.installedVersion ?? "?")
                     : L("device.driver.missing")).foregroundStyle(.secondary)
                Spacer()
                if !c.state.driverInstalled || DriverInstaller.updateAvailable {
                    Button(c.state.driverInstalled ? L("driver.update") : L("driver.install")) { run(DriverInstaller.install) }.disabled(driverBusy)
                }
                if c.state.driverInstalled {
                    Button(L("driver.uninstall")) { run(DriverInstaller.uninstall) }.disabled(driverBusy)
                }
            }
            Text(L("driver.help")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let m = driverMessage { Text(m).font(.caption).foregroundStyle(.orange) }
            Divider()
            Text(L("update.title")).font(.headline)
            Toggle(L("update.auto"), isOn: $updateCheck)
            Toggle(L("update.autoInstall"), isOn: $updateAutoInstall).disabled(!updateCheck).padding(.leading, 20)
            HStack {
                Text(updater.statusText).foregroundStyle(.secondary)
                Spacer()
                Button(L("update.checkNow")) { updater.check(userInitiated: true) }
                    .disabled(updater.status == .checking || updater.status == .downloading || updater.status == .installing)
            }
            Text(L("update.help")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Text(L("general.language")).font(.caption).foregroundStyle(.secondary)
            Text(L("general.privacy")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension GeneralPane {
    private func run(_ job: @escaping () -> String?) {
        driverBusy = true; driverMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let err = job()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                driverBusy = false
                if let err, err != "cancelled" { driverMessage = err }
                c.restartBridges()
            }
        }
    }
}

// MARK: - Headphones

struct EQCurve: View {
    let settings: HeadphoneSettings
    let rate: Double
    var body: some View {
        Canvas { ctx, size in
            let p = settings.cParams(sidetone: SidetoneSettings())
            func x(_ hz: Double) -> CGFloat { CGFloat(log10(hz / 20) / log10(20000 / 20)) * size.width }
            func y(_ db: Double) -> CGFloat { size.height / 2 - CGFloat(db / 15) * size.height / 2 }
            var grid = Path()
            for hz in [50.0, 100, 200, 500, 1000, 2000, 5000, 10000] { grid.move(to: CGPoint(x: x(hz), y: 0)); grid.addLine(to: CGPoint(x: x(hz), y: size.height)) }
            for db in [-12.0, -6, 6, 12] { grid.move(to: CGPoint(x: 0, y: y(db))); grid.addLine(to: CGPoint(x: size.width, y: y(db))) }
            ctx.stroke(grid, with: .color(.primary.opacity(0.07)))
            var zero = Path(); zero.move(to: CGPoint(x: 0, y: y(0))); zero.addLine(to: CGPoint(x: size.width, y: y(0)))
            ctx.stroke(zero, with: .color(.primary.opacity(0.2)))
            var curve = Path()
            var pp = p
            for i in 0...200 {
                let hz = 20 * pow(1000.0, Double(i) / 200)
                let db = Double(es_out_eq_response_db(&pp, rate, hz))
                let pt = CGPoint(x: x(hz), y: y(max(-15, min(15, db))))
                if i == 0 { curve.move(to: pt) } else { curve.addLine(to: pt) }
            }
            ctx.stroke(curve, with: .color(.accentColor), lineWidth: 2)
        }
        .frame(height: 120)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
    }
}

struct HeadphonesPane: View {
    @EnvironmentObject var c: HeadsetController
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("tab.headphones")).font(.title2.bold())
            HStack {
                Toggle(L("eq.enable"), isOn: $c.headphones.eqOn)
                Spacer()
                Picker(L("preset"), selection: Binding(get: { EQPresets.id(for: c.headphones.eqGainsDB) ?? "custom" },
                                                       set: { id in if let p = EQPresets.all.first(where: { $0.id == id }) { c.headphones.eqGainsDB = p.gains } })) {
                    ForEach(EQPresets.all) { Text(L($0.nameKey)).tag($0.id) }
                    if EQPresets.id(for: c.headphones.eqGainsDB) == nil { Text(L("preset.custom")).tag("custom") }
                }.frame(width: 240)
            }
            EQCurve(settings: c.headphones, rate: c.adapterInfo.outRate > 0 ? c.adapterInfo.outRate : 48000)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(0..<HeadphoneSettings.frequencies.count, id: \.self) { i in
                    VStack(spacing: 4) {
                        Text(String(format: "%+.0f", c.headphones.eqGainsDB[i])).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                        VerticalSlider(value: Binding(get: { c.headphones.eqGainsDB[i] }, set: { c.headphones.eqGainsDB[i] = ($0 * 2).rounded() / 2 }), range: -12...12)
                            .frame(width: 22, height: 140)
                        Text(freqLabel(HeadphoneSettings.frequencies[i])).font(.caption2).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity)
                }
            }
            .disabled(!c.headphones.eqOn)
            LabeledSlider(title: L("eq.preamp"), value: $c.headphones.preampDB, range: -12...6)
            Divider()
            Toggle(L("crossfeed"), isOn: $c.headphones.crossfeedOn)
            Text(L("crossfeed.help")).font(.caption).foregroundStyle(.secondary)
            LabeledSlider(title: L("crossfeed.amount"), value: Binding(get: { 15 - c.headphones.crossfeedFeedDB }, set: { c.headphones.crossfeedFeedDB = 15 - $0 }),
                          range: 3...12, format: { String(format: "%.0f / 12", $0 - 2) }).disabled(!c.headphones.crossfeedOn)
            Divider()
            LabeledSlider(title: L("balance"), value: $c.headphones.balance, range: -1...1, step: 0.05,
                          format: { $0 == 0 ? L("balance.center") : ($0 < 0 ? "L \(Int(-$0 * 100)) %" : "R \(Int($0 * 100)) %") })
            Toggle(L("mono"), isOn: $c.headphones.mono)
            Toggle(L("limiter"), isOn: $c.headphones.limiterOn)
            Text(L("limiter.help")).font(.caption).foregroundStyle(.secondary)
            Button(L("reset")) { c.headphones = HeadphoneSettings() }
        }
    }
    private func freqLabel(_ f: Float) -> String { f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))" }
}

/// Vertical slider built from a rotated NSSlider-free SwiftUI drag control.
struct VerticalSlider: View {
    @Binding var value: Float
    let range: ClosedRange<Float>
    var onEnd: (() -> Void)? = nil
    var onReset: (() -> Void)? = nil
    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let frac = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            ZStack {
                Capsule().fill(Color.primary.opacity(0.1)).frame(width: 4)
                Rectangle().fill(Color.primary.opacity(0.25)).frame(width: 10, height: 1).position(x: g.size.width / 2, y: h / 2)
                Circle().fill(Color.accentColor).frame(width: 14, height: 14).shadow(radius: 1)
                    .position(x: g.size.width / 2, y: h - frac * h)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let f = Float(1 - max(0, min(1, v.location.y / h)))
                value = range.lowerBound + f * (range.upperBound - range.lowerBound)
            }.onEnded { _ in onEnd?() })
            .onTapGesture(count: 2) { if let onReset { onReset() } else { value = 0 } }
        }
        .accessibilityElement()
        .accessibilityValue(Text(String(format: "%.1f dB", value)))
        .accessibilityAdjustableAction { dir in value = min(range.upperBound, max(range.lowerBound, value + (dir == .increment ? 1 : -1))); onEnd?() }
    }
}

// MARK: - Microphone

struct MicPane: View {
    @EnvironmentObject var c: HeadsetController
    @StateObject private var meters = MeterModel()
    @State private var lastTake: (URL, URL)?
    @State private var takeError: String?
    @State private var sound: NSSound?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("tab.mic")).font(.title2.bold())
            HStack {
                Picker(L("preset"), selection: Binding(get: { MicPresets.id(for: c.mic) ?? "custom" },
                                                       set: { id in if let p = MicPresets.all.first(where: { $0.id == id }) { c.mic = p.settings } })) {
                    ForEach(MicPresets.all) { Text(L($0.nameKey)).tag($0.id) }
                    if MicPresets.id(for: c.mic) == nil { Text(L("preset.custom")).tag("custom") }
                }.frame(width: 260)
                Spacer()
                Picker("", selection: $c.micBypass) {
                    Text("A " + L("ab.original")).tag(true)
                    Text("B " + L("ab.processed")).tag(false)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 200)
            }
            meterBlock
            testBlock
            Divider()
            stage(L("mic.inputGain"), on: nil) {
                LabeledSlider(title: L("gain"), value: $c.mic.inputGainDB, range: -12...40)
            }
            stage(L("mic.hpf"), on: $c.mic.hpfOn) {
                LabeledSlider(title: L("frequency"), value: $c.mic.hpfHz, range: 40...200, step: 5, format: { "\(Int($0)) Hz" })
            }
            stage(L("mic.noiseSuppression") + " (RNNoise)", on: $c.mic.nsOn) {
                LabeledSlider(title: L("strength"), value: $c.mic.nsStrength, range: 0...1, step: 0.05, format: { "\(Int($0 * 100)) %" })
            }
            stage(L("mic.gate"), on: $c.mic.gateOn) {
                LabeledSlider(title: L("threshold"), value: $c.mic.gateThresholdDB, range: -70 ... -20, step: 1, format: { "\(Int($0)) dBFS" })
                LabeledSlider(title: L("range"), value: $c.mic.gateRangeDB, range: 6...60, step: 1, format: { "\(Int($0)) dB" })
                Toggle(L("mic.gate.vad"), isOn: $c.mic.gateUseVAD)
            }
            stage(L("mic.agc"), on: $c.mic.agcOn) {
                LabeledSlider(title: L("target"), value: $c.mic.agcTargetDB, range: -30 ... -10, step: 1, format: { "\(Int($0)) dBFS" })
                LabeledSlider(title: L("maxGain"), value: $c.mic.agcMaxGainDB, range: 0...30, step: 1)
            }
            stage(L("mic.compressor"), on: $c.mic.compOn) {
                LabeledSlider(title: L("threshold"), value: $c.mic.compThresholdDB, range: -40 ... -6, step: 1, format: { "\(Int($0)) dBFS" })
                LabeledSlider(title: L("ratio"), value: $c.mic.compRatio, range: 1...10, step: 0.5, format: { String(format: "%.1f:1", $0) })
                LabeledSlider(title: L("attack"), value: $c.mic.compAttackMs, range: 1...50, step: 1, format: { "\(Int($0)) ms" })
                LabeledSlider(title: L("release"), value: $c.mic.compReleaseMs, range: 30...800, step: 10, format: { "\(Int($0)) ms" })
                LabeledSlider(title: L("makeup"), value: $c.mic.compMakeupDB, range: 0...12)
            }
            stage(L("mic.deesser"), on: $c.mic.deessOn) {
                LabeledSlider(title: L("frequency"), value: $c.mic.deessFreqHz, range: 3000...10000, step: 100, format: { String(format: "%.1f kHz", $0 / 1000) })
                LabeledSlider(title: L("threshold"), value: $c.mic.deessThresholdDB, range: -50 ... -10, step: 1, format: { "\(Int($0)) dBFS" })
                LabeledSlider(title: L("maxReduction"), value: $c.mic.deessMaxReductionDB, range: 0...18, step: 1)
            }
            stage(L("mic.eq"), on: $c.mic.eqOn) {
                LabeledSlider(title: L("mic.eq.warmth") + " (\(Int(c.mic.eqLowHz)) Hz)", value: $c.mic.eqLowDB, range: -6...6)
                LabeledSlider(title: L("mic.eq.presence") + " (\(String(format: "%.1f", c.mic.eqPresenceHz / 1000)) kHz)", value: $c.mic.eqPresenceDB, range: -6...8)
                LabeledSlider(title: L("mic.eq.air") + " (\(Int(c.mic.eqAirHz / 1000)) kHz)", value: $c.mic.eqAirDB, range: -6...6)
            }
            stage(L("limiter"), on: $c.mic.limiterOn) {
                LabeledSlider(title: L("ceiling"), value: $c.mic.limiterCeilingDB, range: -6...0, step: 0.5, format: { String(format: "%.1f dBFS", $0) })
            }
            stage(L("mic.outputGain"), on: nil) {
                LabeledSlider(title: L("gain"), value: $c.mic.outputGainDB, range: -12...12)
            }
            Text(L("mic.latency", Int(es_mic_latency(es_engine_mic(c.engine))) * 1000 / 48000)).font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { meters.start(c) }
        .onDisappear { meters.stop() }
    }

    private var meterBlock: some View {
        let m = meters.mic
        return VStack(alignment: .leading, spacing: 6) {
            HStack { Text(L("meter.in")).frame(width: 70, alignment: .leading); LevelMeter(rms: m.inRms, peak: m.inPeak, height: 8) }
            HStack { Text(L("meter.out")).frame(width: 70, alignment: .leading); LevelMeter(rms: m.outRms, peak: m.outPeak, height: 8) }
            HStack(spacing: 14) {
                chip(L("meter.voice"), String(format: "%.0f %%", m.vad * 100))
                chip(L("mic.gate"), m.gateDB.dbString)
                chip(L("mic.agc"), m.agcDB.dbString)
                chip(L("mic.compressor"), m.compDB.dbString)
                chip(L("mic.deesser"), m.deessDB.dbString)
                chip(L("limiter"), m.limDB.dbString)
            }.font(.caption)
            if !c.micRunning { Text(L("mic.notRunning")).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }

    private func chip(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(t).foregroundStyle(.secondary); Text(v).monospacedDigit() }
    }

    private var testBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(c.recording == nil ? L("test.record") : L("test.recording")) {
                    takeError = nil
                    c.recordTest(seconds: 8) { result in
                        switch result {
                        case .success(let urls): lastTake = urls
                        case .failure(let e): takeError = "\(e)"
                        }
                    }
                }.disabled(c.recording != nil || !c.state.connected)
                if c.recording != nil { ProgressView(value: c.recordingProgress).frame(width: 120) }
                if let t = lastTake {
                    Button("▶ A " + L("ab.original")) { play(t.0) }
                    Button("▶ B " + L("ab.processed")) { play(t.1) }
                    Button { NSWorkspace.shared.activateFileViewerSelecting([t.0, t.1]) } label: { Image(systemName: "folder") }
                }
            }
            Text(L("test.help")).font(.caption).foregroundStyle(.secondary)
            if let e = takeError { Text(e).font(.caption).foregroundStyle(.orange) }
        }
    }

    private func play(_ url: URL) { sound?.stop(); sound = NSSound(contentsOf: url, byReference: true); sound?.play() }

    @ViewBuilder
    private func stage<Content: View>(_ title: String, on: Binding<Bool>?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let on { Toggle(isOn: on) { Text(title).font(.headline) } } else { Text(title).font(.headline) }
            VStack(alignment: .leading, spacing: 4) { content() }
                .padding(.leading, 20)
                .disabled(on.map { !$0.wrappedValue } ?? false)
                .opacity(on.map { $0.wrappedValue ? 1 : 0.5 } ?? 1)
        }
    }
}

// MARK: - Sidetone

struct SidetonePane: View {
    @EnvironmentObject var c: HeadsetController
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("tab.sidetone")).font(.title2.bold())
            Text(L("sidetone.help")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle(L("sidetone.enable"), isOn: $c.sidetone.enabled)
            LabeledSlider(title: L("volume"), value: $c.sidetone.gainDB, range: -40...6, step: 1).disabled(!c.sidetone.enabled)
            Picker(L("sidetone.source"), selection: $c.sidetone.processed) {
                Text(L("sidetone.direct")).tag(false)
                Text(L("sidetone.processed")).tag(true)
            }.pickerStyle(.radioGroup)
            Text(L("sidetone.latency", c.general.lowLatency ? 128 : 512)).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Device / diagnostics

struct DevicePane: View {
    @EnvironmentObject var c: HeadsetController
    @EnvironmentObject var hid: HIDMonitor
    @State private var listening = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("tab.device")).font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row(L("device.adapter"), c.state.connected ? L("yes") : L("no"))
                row(L("device.driver"), c.state.driverInstalled ? L("device.driver.ok") : L("device.driver.missing"))
                row(L("device.output"), fmt(c.adapterInfo.outRate, c.adapterInfo.outChannels, c.adapterInfo.outBits, c.adapterInfo.outRates))
                row(L("device.input"), fmt(c.adapterInfo.inRate, c.adapterInfo.inChannels, c.adapterInfo.inBits, c.adapterInfo.inRates))
                row(L("device.bridges"), "\(L("section.headphones")): \(c.outputRunning ? L("running") : L("idle")) · \(L("section.mic")): \(c.micRunning ? L("running") : L("idle"))")
                row(L("device.defaults"), "\(c.isDefaultOutput ? "✓" : "–") \(L("device.output")) · \(c.isDefaultInput ? "✓" : "–") \(L("device.input"))")
            }
            Text(L("device.resampling")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Text(L("hid.title")).font(.headline)
                Spacer()
                Toggle(L("hid.listen"), isOn: Binding(get: { listening }, set: { on in listening = on; on ? hid.start() : hid.stop() }))
                Button(L("clear")) { hid.clear() }
            }
            Text(L("hid.help")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(hid.reports.suffix(80)) { r in
                        Text("\(timeString(r.time))  0x\(String(r.reportID, radix: 16))  \(r.hex)").font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                    }
                    if hid.reports.isEmpty { Text(listening ? L("hid.none") : "—").font(.caption).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 120).padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
            Divider()
            HStack {
                Text(L("log")).font(.headline)
                Spacer()
                Button(L("copyDiagnostics")) { copyDiagnostics() }
            }
            ScrollView {
                Text(Log.all.suffix(60).joined(separator: "\n")).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 120).padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        GridRow { Text(k).foregroundStyle(.secondary); Text(v).textSelection(.enabled) }
    }
    private func fmt(_ rate: Double, _ ch: Int, _ bits: UInt32, _ rates: [Double]) -> String {
        guard rate > 0 else { return "—" }
        return "\(Int(rate)) Hz · \(ch) ch · \(bits)-bit (\(rates.map { "\(Int($0 / 1000))" }.joined(separator: "/")) kHz)"
    }
    private func timeString(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f.string(from: d) }

    private func copyDiagnostics() {
        let i = c.adapterInfo
        var s = "Earshot \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "")\n"
        s += "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n"
        s += "adapter: \(c.state.connected), driver: \(c.state.driverInstalled)\n"
        s += "out: \(fmt(i.outRate, i.outChannels, i.outBits, i.outRates))\nin: \(fmt(i.inRate, i.inChannels, i.inBits, i.inRates))\n"
        s += "bridges: out \(c.outputRunning), mic \(c.micRunning)\n\n" + Log.all.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

// MARK: - About

struct AboutPane: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading) {
                    Text("Earshot").font(.title.bold())
                    Text(L("about.version", (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev")).foregroundStyle(.secondary)
                }
            }
            Text(L("about.tagline")).fixedSize(horizontal: false, vertical: true)
            Text(L("about.disclaimer")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Text(L("about.credits")).font(.headline)
            Text(L("about.credits.eolyra")).font(.callout).fixedSize(horizontal: false, vertical: true)
            Text(L("about.credits.rnnoise")).font(.callout).fixedSize(horizontal: false, vertical: true)
            Text(L("about.license")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("github.com/farazfarid/Earshot").font(.callout.monospaced()).textSelection(.enabled)
        }
    }
}
