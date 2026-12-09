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
    var tone: Tone {
        switch self {
        case .general: return .gray
        case .headset: return .blue
        case .headphones: return .green
        case .mic: return .yellow
        case .sidetone: return .purple
        case .device: return .gray
        case .about: return .gray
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
                Label { Text(t.title).font(.system(size: 13)) } icon: { IconChip(systemImage: t.icon, tone: t.tone, size: 22) }
                    .padding(.vertical, 2).tag(t)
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
                .padding(.horizontal, 28).padding(.vertical, 24)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.canvas)
        }
        .tint(Theme.ink)
        .frame(minWidth: 720, minHeight: 560)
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
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(tab: .general)
            SettingsSection(title: L("general.section.behavior")) {
                ToggleRow(icon: "arrow.triangle.swap", tone: .blue, title: L("general.autoSwitch"), subtitle: L("general.autoSwitch.help"),
                          isOn: $c.general.autoSwitchDefault)
                Hairline(inset: 52)
                ToggleRow(icon: "bell", tone: .blue, title: L("general.systemSounds"), isOn: $c.general.switchSystemSounds)
                Hairline(inset: 52)
                ToggleRow(icon: "power", tone: .blue, title: L("general.launchAtLogin"), subtitle: loginError, isOn: Binding(get: { loginItem }, set: { on in
                    do { try LoginItem.set(on); loginError = nil } catch { loginError = error.localizedDescription }
                    loginItem = LoginItem.isEnabled
                }))
            }
            SettingsSection(title: L("general.section.performance")) {
                ToggleRow(icon: "bolt", tone: .yellow, title: L("general.lowLatency"), subtitle: L("general.lowLatency.help"), isOn: $c.general.lowLatency)
                Hairline(inset: 52)
                ToggleRow(icon: "timer", tone: .yellow, title: L("general.keepMicWarm"), subtitle: L("general.keepMicWarm.help"), isOn: $c.general.keepMicWarm)
            }
            SettingsSection(title: L("general.section.mute")) {
                SettingRow(icon: "keyboard", tone: .red, title: L("general.muteHotkey.short")) {
                    HStack(spacing: 3) { ForEach(Hotkey.micMuteKeys, id: \.self) { KeyCap(key: $0) } }
                    Toggle("", isOn: $muteHotkey).toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
                Hairline(inset: 52)
                ToggleRow(icon: "speaker.wave.1", tone: .red, title: L("general.muteSound"), isOn: $muteSound).disabled(!muteHotkey)
            }
            SettingsSection(title: L("driver.title"), footer: driverMessage ?? L("driver.help")) {
                SettingRow(icon: "puzzlepiece.extension", tone: c.state.driverInstalled ? .green : .yellow,
                           title: c.state.driverInstalled ? L("driver.status.installed", DriverInstaller.installedVersion ?? "?") : L("device.driver.missing")) {
                    if !c.state.driverInstalled || DriverInstaller.updateAvailable {
                        Button(c.state.driverInstalled ? L("driver.update") : L("driver.install")) { run(DriverInstaller.install) }
                            .buttonStyle(.ink).disabled(driverBusy)
                    }
                    if c.state.driverInstalled {
                        Button(L("driver.uninstall")) { run(DriverInstaller.uninstall) }.buttonStyle(.outline).disabled(driverBusy)
                    }
                }
            }
            SettingsSection(title: L("update.title"), footer: L("update.help")) {
                ToggleRow(icon: "arrow.triangle.2.circlepath", tone: .green, title: L("update.auto"), isOn: $updateCheck)
                Hairline(inset: 52)
                ToggleRow(icon: "square.and.arrow.down", tone: .green, title: L("update.autoInstall"), isOn: $updateAutoInstall).disabled(!updateCheck)
                Hairline(inset: 52)
                SettingRow(icon: "shippingbox", tone: .green, title: updater.statusText) {
                    Button(L("update.checkNow")) { updater.check(userInitiated: true) }.buttonStyle(.outline)
                        .disabled(updater.status == .checking || updater.status == .downloading || updater.status == .installing)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Label(L("general.privacy"), systemImage: "lock")
                Label(L("general.language"), systemImage: "globe")
            }
            .font(.system(size: 11.5)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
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
            ctx.stroke(curve, with: .color(Theme.ink), lineWidth: 2)
        }
        .frame(height: 120)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.well))
    }
}

struct HeadphonesPane: View {
    @EnvironmentObject var c: HeadsetController
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(tab: .headphones)
            SettingsSection(title: L("eq.section")) {
                SettingRow(icon: "slider.vertical.3", tone: .green, title: L("eq.enable")) {
                    ChoiceMenu(selection: Binding(get: { EQPresets.id(for: c.headphones.eqGainsDB) ?? "custom" },
                                                  set: { id in if let p = EQPresets.all.first(where: { $0.id == id }) { c.headphones.eqGainsDB = p.gains } }),
                               options: EQPresets.all.map { ($0.id, L($0.nameKey)) } + (EQPresets.id(for: c.headphones.eqGainsDB) == nil ? [("custom", L("preset.custom"))] : []))
                        .disabled(!c.headphones.eqOn)
                    Toggle("", isOn: $c.headphones.eqOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
                Hairline()
                VStack(spacing: 14) {
                    EQCurve(settings: c.headphones, rate: c.adapterInfo.outRate > 0 ? c.adapterInfo.outRate : 48000)
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(0..<HeadphoneSettings.frequencies.count, id: \.self) { i in
                            VStack(spacing: 6) {
                                Text(String(format: "%+.0f", c.headphones.eqGainsDB[i])).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Theme.secondary)
                                VerticalSlider(value: Binding(get: { c.headphones.eqGainsDB[i] }, set: { c.headphones.eqGainsDB[i] = ($0 * 2).rounded() / 2 }), range: -12...12)
                                    .frame(width: 22, height: 130)
                                Text(freqLabel(HeadphoneSettings.frequencies[i])).font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
                            }.frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(14)
                .disabled(!c.headphones.eqOn).opacity(c.headphones.eqOn ? 1 : 0.5)
                Hairline()
                SliderRow(icon: "dial.min", tone: .green, title: L("eq.preamp"), value: $c.headphones.preampDB, range: -12...6)
            }
            SettingsSection(title: L("headphones.section.playback")) {
                ToggleRow(icon: "arrow.left.and.right.circle", tone: .green, title: L("crossfeed"), subtitle: L("crossfeed.help"), isOn: $c.headphones.crossfeedOn)
                SliderRow(title: L("crossfeed.amount"), value: Binding(get: { 15 - c.headphones.crossfeedFeedDB }, set: { c.headphones.crossfeedFeedDB = 15 - $0 }),
                          range: 3...12, format: { String(format: "%.0f / 12", $0 - 2) }, indent: true)
                    .disabled(!c.headphones.crossfeedOn).opacity(c.headphones.crossfeedOn ? 1 : 0.5)
                Hairline(inset: 52)
                SliderRow(icon: "dial.min", tone: .green, title: L("balance"), value: $c.headphones.balance, range: -1...1, step: 0.05,
                          format: { $0 == 0 ? L("balance.center") : ($0 < 0 ? "L \(Int(-$0 * 100)) %" : "R \(Int($0 * 100)) %") })
                Hairline(inset: 52)
                ToggleRow(icon: "circle.lefthalf.filled", tone: .green, title: L("mono"), isOn: $c.headphones.mono)
                Hairline(inset: 52)
                ToggleRow(icon: "shield.lefthalf.filled", tone: .green, title: L("limiter"), subtitle: L("limiter.help"), isOn: $c.headphones.limiterOn)
            }
            Button(L("reset")) { c.headphones = HeadphoneSettings() }.buttonStyle(.outline)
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
                Capsule().fill(Theme.well).frame(width: 4)
                Capsule().fill(Theme.ink).frame(width: 4, height: abs(frac - 0.5) * h)
                    .position(x: g.size.width / 2, y: h - (frac + 0.5) / 2 * h)
                Rectangle().fill(Theme.line).frame(width: 12, height: 1).position(x: g.size.width / 2, y: h / 2)
                Circle().fill(Color(light: 0xFFFFFF, dark: 0x3A3A3C)).frame(width: 15, height: 15)
                    .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2))
                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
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
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(tab: .mic)
            SettingsSection(title: L("mic.section.levels")) {
                SettingRow(icon: "wand.and.stars", tone: .yellow, title: L("preset")) {
                    ChoiceMenu(selection: Binding(get: { MicPresets.id(for: c.mic) ?? "custom" },
                                                  set: { id in if let p = MicPresets.all.first(where: { $0.id == id }) { c.mic = p.settings } }),
                               options: MicPresets.all.map { ($0.id, L($0.nameKey)) } + (MicPresets.id(for: c.mic) == nil ? [("custom", L("preset.custom"))] : []))
                }
                Hairline(inset: 52)
                SettingRow(icon: "arrow.left.arrow.right", tone: .yellow, title: L("ab.title"), subtitle: L("ab.help")) {
                    Segmented(selection: $c.micBypass, options: [(true, "A · " + L("ab.original"), nil), (false, "B · " + L("ab.processed"), nil)])
                        .frame(width: 230)
                }
                Hairline()
                meterBlock
            }
            SettingsSection(title: L("mic.section.test"), footer: takeError ?? L("test.help")) { testBlock }
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: L("mic.section.chain")).padding(.leading, 4)
                stage(L("mic.inputGain"), icon: "dial.min", on: nil) {
                    SliderRow(title: L("gain"), value: $c.mic.inputGainDB, range: -12...40, indent: true)
                }
                stage(L("mic.hpf"), icon: "chart.line.downtrend.xyaxis", on: $c.mic.hpfOn) {
                    SliderRow(title: L("frequency"), value: $c.mic.hpfHz, range: 40...200, step: 5, format: { "\(Int($0)) Hz" }, indent: true)
                }
                stage(L("mic.noiseSuppression") + " (RNNoise)", icon: "waveform.badge.minus", on: $c.mic.nsOn) {
                    SliderRow(title: L("strength"), value: $c.mic.nsStrength, range: 0...1, step: 0.05, format: { "\(Int($0 * 100)) %" }, indent: true)
                }
                stage(L("mic.gate"), icon: "hand.raised", on: $c.mic.gateOn) {
                    SliderRow(title: L("threshold"), value: $c.mic.gateThresholdDB, range: -70 ... -20, step: 1, format: { "\(Int($0)) dBFS" }, indent: true)
                    SliderRow(title: L("range"), value: $c.mic.gateRangeDB, range: 6...60, step: 1, format: { "\(Int($0)) dB" }, indent: true)
                    HStack {
                        Text(L("mic.gate.vad")).font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
                        Spacer()
                        Toggle("", isOn: $c.mic.gateUseVAD).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    }.padding(.leading, 52).padding(.trailing, 14).padding(.vertical, 6)
                }
                stage(L("mic.agc"), icon: "speedometer", on: $c.mic.agcOn) {
                    SliderRow(title: L("target"), value: $c.mic.agcTargetDB, range: -30 ... -10, step: 1, format: { "\(Int($0)) dBFS" }, indent: true)
                    SliderRow(title: L("maxGain"), value: $c.mic.agcMaxGainDB, range: 0...30, step: 1, indent: true)
                }
                stage(L("mic.compressor"), icon: "arrow.down.right.and.arrow.up.left", on: $c.mic.compOn) {
                    SliderRow(title: L("threshold"), value: $c.mic.compThresholdDB, range: -40 ... -6, step: 1, format: { "\(Int($0)) dBFS" }, indent: true)
                    SliderRow(title: L("ratio"), value: $c.mic.compRatio, range: 1...10, step: 0.5, format: { String(format: "%.1f:1", $0) }, indent: true)
                    SliderRow(title: L("attack"), value: $c.mic.compAttackMs, range: 1...50, step: 1, format: { "\(Int($0)) ms" }, indent: true)
                    SliderRow(title: L("release"), value: $c.mic.compReleaseMs, range: 30...800, step: 10, format: { "\(Int($0)) ms" }, indent: true)
                    SliderRow(title: L("makeup"), value: $c.mic.compMakeupDB, range: 0...12, indent: true)
                }
                stage(L("mic.deesser"), icon: "s.circle", on: $c.mic.deessOn) {
                    SliderRow(title: L("frequency"), value: $c.mic.deessFreqHz, range: 3000...10000, step: 100, format: { String(format: "%.1f kHz", $0 / 1000) }, indent: true)
                    SliderRow(title: L("threshold"), value: $c.mic.deessThresholdDB, range: -50 ... -10, step: 1, format: { "\(Int($0)) dBFS" }, indent: true)
                    SliderRow(title: L("maxReduction"), value: $c.mic.deessMaxReductionDB, range: 0...18, step: 1, indent: true)
                }
                stage(L("mic.eq"), icon: "slider.vertical.3", on: $c.mic.eqOn) {
                    SliderRow(title: L("mic.eq.warmth") + " (\(Int(c.mic.eqLowHz)) Hz)", value: $c.mic.eqLowDB, range: -6...6, indent: true)
                    SliderRow(title: L("mic.eq.presence") + " (\(String(format: "%.1f", c.mic.eqPresenceHz / 1000)) kHz)", value: $c.mic.eqPresenceDB, range: -6...8, indent: true)
                    SliderRow(title: L("mic.eq.air") + " (\(Int(c.mic.eqAirHz / 1000)) kHz)", value: $c.mic.eqAirDB, range: -6...6, indent: true)
                }
                stage(L("limiter"), icon: "shield.lefthalf.filled", on: $c.mic.limiterOn) {
                    SliderRow(title: L("ceiling"), value: $c.mic.limiterCeilingDB, range: -6...0, step: 0.5, format: { String(format: "%.1f dBFS", $0) }, indent: true)
                }
                stage(L("mic.outputGain"), icon: "speaker.wave.2", on: nil) {
                    SliderRow(title: L("gain"), value: $c.mic.outputGainDB, range: -12...12, indent: true)
                }
                Label(L("mic.latency", Int(es_mic_latency(es_engine_mic(c.engine))) * 1000 / 48000), systemImage: "clock")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
            }
        }
        .onAppear { meters.start(c) }
        .onDisappear { meters.stop() }
    }

    private var meterBlock: some View {
        let m = meters.mic
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(L("meter.in")).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).frame(width: 56, alignment: .leading)
                LevelMeter(rms: m.inRms, peak: m.inPeak, height: 6)
            }
            HStack(spacing: 10) {
                Text(L("meter.out")).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).frame(width: 56, alignment: .leading)
                LevelMeter(rms: m.outRms, peak: m.outPeak, height: 6)
            }
            HStack(spacing: 6) {
                chip(L("meter.voice"), String(format: "%.0f %%", m.vad * 100))
                chip(L("mic.gate"), m.gateDB.dbString)
                chip(L("mic.agc"), m.agcDB.dbString)
                chip(L("mic.compressor"), m.compDB.dbString)
                chip(L("mic.deesser"), m.deessDB.dbString)
                chip(L("limiter"), m.limDB.dbString)
            }
            if !c.micRunning { Label(L("mic.notRunning"), systemImage: "moon.zzz").font(.system(size: 11.5)).foregroundStyle(Theme.secondary) }
        }
        .padding(14)
    }

    private func chip(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 10)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Text(v).font(.system(size: 11.5, weight: .medium).monospacedDigit()).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.well))
    }

    private var testBlock: some View {
        SettingRow(icon: "record.circle", tone: .red, title: c.recording == nil ? L("test.record") : L("test.recording")) {
            if c.recording != nil { ProgressView(value: c.recordingProgress).frame(width: 110) }
            if let t = lastTake {
                Button { play(t.0) } label: { Label("A", systemImage: "play.fill") }.buttonStyle(.outline).help(L("ab.original"))
                Button { play(t.1) } label: { Label("B", systemImage: "play.fill") }.buttonStyle(.outline).help(L("ab.processed"))
                IconButton(systemImage: "folder", help: "Finder") { NSWorkspace.shared.activateFileViewerSelecting([t.0, t.1]) }
            }
            Button(L("test.start")) {
                takeError = nil
                c.recordTest(seconds: 8) { result in
                    switch result {
                    case .success(let urls): lastTake = urls
                    case .failure(let e): takeError = "\(e)"
                    }
                }
            }
            .buttonStyle(.ink).disabled(c.recording != nil || !c.state.connected)
        }
    }

    private func play(_ url: URL) { sound?.stop(); sound = NSSound(contentsOf: url, byReference: true); sound?.play() }

    @ViewBuilder
    private func stage<Content: View>(_ title: String, icon: String, on: Binding<Bool>?, @ViewBuilder content: () -> Content) -> some View {
        let active = on?.wrappedValue ?? true
        Card {
            if let on {
                ToggleRow(icon: icon, tone: active ? .yellow : .gray, title: title, isOn: on)
            } else {
                SettingRow(icon: icon, tone: .yellow, title: title)
            }
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(.bottom, 6)
                .disabled(!active)
                .opacity(active ? 1 : 0.45)
        }
    }
}

// MARK: - Sidetone

struct SidetonePane: View {
    @EnvironmentObject var c: HeadsetController
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(tab: .sidetone)
            SettingsSection(title: L("section.sidetone"), footer: L("sidetone.help")) {
                ToggleRow(icon: "ear", tone: .purple, title: L("sidetone.enable"), isOn: $c.sidetone.enabled)
                Hairline(inset: 52)
                SliderRow(icon: "speaker.wave.2", tone: .purple, title: L("volume"), value: $c.sidetone.gainDB, range: -40...6, step: 1)
                    .disabled(!c.sidetone.enabled).opacity(c.sidetone.enabled ? 1 : 0.5)
                Hairline(inset: 52)
                SettingRow(icon: "waveform", tone: .purple, title: L("sidetone.source")) {
                    Segmented(selection: $c.sidetone.processed, options: [(false, L("sidetone.direct"), nil), (true, L("sidetone.processed"), nil)])
                        .frame(width: 240)
                }
            }
            Label(L("sidetone.latency", c.general.lowLatency ? 128 : 512), systemImage: "clock")
                .font(.system(size: 11.5)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
        }
    }
}

// MARK: - Device / diagnostics

struct DevicePane: View {
    @EnvironmentObject var c: HeadsetController
    @EnvironmentObject var hid: HIDMonitor
    @State private var listening = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(tab: .device)
            SettingsSection(title: L("device.section.status"), footer: L("device.resampling")) {
                row("cable.connector", L("device.adapter"), c.state.connected ? L("yes") : L("no"), ok: c.state.connected)
                Hairline(inset: 52)
                row("puzzlepiece.extension", L("device.driver"), c.state.driverInstalled ? L("device.driver.ok") : L("device.driver.missing"), ok: c.state.driverInstalled)
                Hairline(inset: 52)
                row("headphones", L("device.output"), fmt(c.adapterInfo.outRate, c.adapterInfo.outChannels, c.adapterInfo.outBits, c.adapterInfo.outRates))
                Hairline(inset: 52)
                row("mic", L("device.input"), fmt(c.adapterInfo.inRate, c.adapterInfo.inChannels, c.adapterInfo.inBits, c.adapterInfo.inRates))
                Hairline(inset: 52)
                row("arrow.triangle.branch", L("device.bridges"), "\(L("section.headphones")): \(c.outputRunning ? L("running") : L("idle")) · \(L("section.mic")): \(c.micRunning ? L("running") : L("idle"))")
                Hairline(inset: 52)
                row("checkmark.circle", L("device.defaults"), "\(c.isDefaultOutput ? "✓" : "–") \(L("device.output")) · \(c.isDefaultInput ? "✓" : "–") \(L("device.input"))")
            }
            SettingsSection(title: L("hid.title"), footer: L("hid.help")) {
                SettingRow(icon: "dot.radiowaves.left.and.right", tone: .gray, title: L("hid.listen")) {
                    Button(L("clear")) { hid.clear() }.buttonStyle(.outline)
                    Toggle("", isOn: Binding(get: { listening }, set: { on in listening = on; on ? hid.start() : hid.stop() }))
                        .toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
                Hairline()
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(hid.reports.suffix(80)) { r in
                            Text("\(timeString(r.time))  0x\(String(r.reportID, radix: 16))  \(r.hex)").font(.system(size: 10.5, design: .monospaced)).textSelection(.enabled)
                        }
                        if hid.reports.isEmpty { Text(listening ? L("hid.none") : "—").font(.caption).foregroundStyle(Theme.secondary) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 110).padding(12)
            }
            SettingsSection(title: L("log")) {
                SettingRow(icon: "doc.text", tone: .gray, title: L("log")) {
                    Button(L("copyDiagnostics")) { copyDiagnostics() }.buttonStyle(.outline)
                }
                Hairline()
                ScrollView {
                    Text(Log.all.suffix(60).joined(separator: "\n")).font(.system(size: 10.5, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 130).padding(12)
            }
        }
    }

    private func row(_ icon: String, _ k: String, _ v: String, ok: Bool? = nil) -> some View {
        SettingRow(icon: icon, tone: ok == nil ? .gray : ok! ? .green : .red, title: k) {
            Text(v).font(.system(size: 12)).foregroundStyle(Theme.secondary).textSelection(.enabled).multilineTextAlignment(.trailing)
        }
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
        VStack(alignment: .leading, spacing: 22) {
            Card(padding: 24) {
                VStack(alignment: .leading, spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Earshot").font(.system(size: 24, weight: .semibold)).tracking(-0.6)
                        Text(L("about.version", (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev"))
                            .font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
                    }
                    Text(L("about.tagline")).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Link(destination: URL(string: "https://github.com/farazfarid/Earshot")!) {
                            Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                        }.buttonStyle(.ink)
                        Link(destination: URL(string: "https://earshot.farazfarid.com")!) {
                            Label(L("about.website"), systemImage: "globe")
                        }.buttonStyle(.outline)
                    }
                }
            }
            SettingsSection(title: L("about.credits")) {
                SettingRow(icon: "hammer", tone: .blue, title: "Eolyra", subtitle: L("about.credits.eolyra"))
                Hairline(inset: 52)
                SettingRow(icon: "waveform.badge.minus", tone: .yellow, title: "RNNoise", subtitle: L("about.credits.rnnoise"))
                Hairline(inset: 52)
                SettingRow(icon: "doc.plaintext", tone: .green, title: "MIT", subtitle: L("about.license"))
            }
            Text(L("about.disclaimer")).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
        }
    }
}
