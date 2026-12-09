// Menu bar popover: quick settings and insights.
// SPDX-License-Identifier: MIT
import Charts
import EarshotCore
import SwiftUI

enum PopoverPage: String { case controls, insights }

struct PopoverView: View {
    @EnvironmentObject var c: HeadsetController
    @EnvironmentObject var insights: Insights
    @EnvironmentObject var link: AdapterLink
    @StateObject private var meters = MeterModel()
    @AppStorage("popoverPage") private var page = PopoverPage.controls.rawValue
    @State private var installing = false
    @State private var installError: String?
    let openSettings: (SettingsTab) -> Void
    var preview = false   // snapshot mode: show the controls even without the driver

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !c.state.driverInstalled && !preview {
                driverMissing
            } else {
                Picker("", selection: $page) {
                    Text(L("page.controls")).tag(PopoverPage.controls.rawValue)
                    Text(L("page.insights")).tag(PopoverPage.insights.rawValue)
                }.pickerStyle(.segmented).labelsHidden()
                if page == PopoverPage.insights.rawValue {
                    InsightsView()
                } else {
                    tiles
                    headphoneSection
                    if link.phase == .ready {
                        Divider()
                        HeadsetPopoverSection()
                    }
                    Divider()
                    micSection
                    if c.sidetone.enabled { sidetoneSlider }
                }
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { meters.start(c) }
        .onDisappear { meters.stop() }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "headphones").font(.system(size: 22))
                Circle().fill(c.state.connected ? Color.green : Color.secondary.opacity(0.5)).frame(width: 8, height: 8)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Earshot").font(.headline)
                Text(statusLine).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if let b = link.headset.battery { BatteryBadge(percent: b) }
            if (c.state.driverInstalled && c.micRunning) || preview {
                MiniMeter(level: meters.mic.outRms).help(L("section.mic"))
            }
        }
    }

    private var statusLine: String {
        if preview { return (link.headset.name ?? L("status.connected")) + " · 48 kHz" }
        if !c.state.driverInstalled { return L("status.driverMissing") }
        guard c.state.connected else { return L("status.disconnected") }
        var s = link.headset.name ?? L("status.connected")
        if c.adapterInfo.outRate > 0 { s += " · \(Int(c.adapterInfo.outRate / 1000)) kHz" }
        if let e = c.lastError { s = e }
        else if !c.isDefaultOutput || !c.isDefaultInput { s += " · " + L("status.notDefault") }
        return s
    }

    private var driverMissing: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("driver.missing.title")).font(.subheadline.weight(.semibold))
            Text(L("driver.missing.body")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(installing ? L("driver.installing") : L("driver.install")) { install() }
                    .buttonStyle(.borderedProminent).disabled(installing)
                if installing { ProgressView().controlSize(.small) }
            }
            if let e = installError { Text(e).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func install() {
        installing = true; installError = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let err = DriverInstaller.install()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                installing = false
                if let err, err != "cancelled" { installError = err }
                c.restartBridges()
            }
        }
    }

    // MARK: quick settings

    private var tiles: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            QuickTile(title: c.micMuted ? L("tile.micOff") : L("tile.micOn"), systemImage: c.micMuted ? "mic.slash.fill" : "mic.fill",
                      on: !c.micMuted, tint: c.micMuted ? .red : .accentColor, help: L("tile.mic.help")) { c.setMicMuted(!c.micMuted) }
            QuickTile(title: L("tile.noise"), systemImage: "waveform.badge.minus", on: c.mic.nsOn && !c.micBypass,
                      help: L("mic.noiseSuppression")) { c.mic.nsOn.toggle() }
                .disabled(!c.noiseSuppressionAvailable)
            QuickTile(title: L("tile.sidetone"), systemImage: "ear", on: c.sidetone.enabled, help: L("sidetone.help")) { c.sidetone.enabled.toggle() }
            QuickTile(title: L("tile.eq"), systemImage: "slider.vertical.3", on: c.headphones.eqOn, help: L("eq.enable")) { c.headphones.eqOn.toggle() }
        }
    }

    private var headphoneSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { c.setHeadphoneMuted(!c.headphoneMuted) } label: {
                    Image(systemName: c.headphoneMuted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 18)
                }.buttonStyle(.borderless).help(L("mute"))
                Slider(value: Binding(get: { Double(c.headphoneVolume) }, set: { c.setHeadphoneVolume(Float($0)) }), in: 0...1)
                Text("\(Int((c.headphoneVolume * 100).rounded())) %").monospacedDigit().frame(width: 40, alignment: .trailing).foregroundStyle(.secondary)
            }
            HStack {
                Text(L("eq")).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                Picker("", selection: eqPresetBinding) {
                    ForEach(EQPresets.all) { Text(L($0.nameKey)).tag($0.id) }
                    if EQPresets.id(for: c.headphones.eqGainsDB) == nil { Text(L("preset.custom")).tag("custom") }
                }.labelsHidden().disabled(!c.headphones.eqOn)
            }
        }
    }

    private var eqPresetBinding: Binding<String> {
        Binding(get: { EQPresets.id(for: c.headphones.eqGainsDB) ?? "custom" },
                set: { id in if let p = EQPresets.all.first(where: { $0.id == id }) { c.headphones.eqGainsDB = p.gains } })
    }

    private var micSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if c.micPermission == .denied {
                Text(L("mic.permissionDenied")).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Image(systemName: "mic").foregroundStyle(.secondary).frame(width: 18)
                Slider(value: Binding(get: { Double(c.micVolume) }, set: { c.setMicVolume(Float($0)) }), in: 0...1)
                Text("\(Int((c.micVolume * 100).rounded())) %").monospacedDigit().frame(width: 40, alignment: .trailing).foregroundStyle(.secondary)
            }
            LevelMeter(rms: meters.mic.outRms, peak: meters.mic.outPeak)
            HStack {
                Text(L("preset")).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                Picker("", selection: micPresetBinding) {
                    ForEach(MicPresets.all) { Text(L($0.nameKey)).tag($0.id) }
                    if MicPresets.id(for: c.mic) == nil { Text(L("preset.custom")).tag("custom") }
                }.labelsHidden()
            }
            HStack {
                Text("A/B").foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
                Picker("", selection: $c.micBypass) {
                    Text(L("ab.original")).tag(true)
                    Text(L("ab.processed")).tag(false)
                }.pickerStyle(.segmented).labelsHidden().help(L("ab.help"))
            }
        }
    }

    private var micPresetBinding: Binding<String> {
        Binding(get: { MicPresets.id(for: c.mic) ?? "custom" },
                set: { id in if let p = MicPresets.all.first(where: { $0.id == id }) { c.mic = p.settings } })
    }

    private var sidetoneSlider: some View {
        HStack {
            Image(systemName: "ear").foregroundStyle(.secondary).frame(width: 18).help(L("section.sidetone"))
            Slider(value: Binding(get: { Double(c.sidetone.gainDB) }, set: { c.sidetone.gainDB = Float($0.rounded()) }), in: -40...6)
            Text(String(format: "%.0f dB", c.sidetone.gainDB)).monospacedDigit().frame(width: 48, alignment: .trailing).foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        HStack {
            if c.state.connected && c.state.driverInstalled && (!c.isDefaultOutput || !c.isDefaultInput) {
                Button(L("useAsDefault")) { c.useVirtualAsDefault() }
            } else if c.state.driverInstalled || preview {
                Text(L("hotkey.hint", Hotkey.micMuteDisplay)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { openSettings(.general) } label: { Image(systemName: "gearshape") }.help(L("settings.title"))
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help(L("quit"))
        }
        .buttonStyle(.borderless)
    }
}

/// Control Center–style toggle tile.
struct QuickTile: View {
    let title: String
    let systemImage: String
    let on: Bool
    var tint: Color = .accentColor
    var help: String = ""
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(on ? tint : Color.primary.opacity(0.1))
                    Image(systemName: systemImage).font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(on ? Color.white : Color.primary)
                }.frame(width: 34, height: 34)
                Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(.easeOut(duration: 0.15), value: on)
    }
}

/// Five small bars that follow the mic level (header).
struct MiniMeter: View {
    let level: Float
    var body: some View {
        let db = level > 1e-6 ? 20 * log10(level) : -100
        let lit = Int(max(0, min(5, (db + 60) / 10)))
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1).fill(i < lit ? Color.green : Color.primary.opacity(0.15))
                    .frame(width: 3, height: CGFloat(5 + i * 3))
            }
        }
    }
}

// MARK: - Insights

struct InsightsView: View {
    @EnvironmentObject var insights: Insights
    @State private var confirmReset = false

    var body: some View {
        let t = insights.today
        VStack(alignment: .leading, spacing: 10) {
            Text(L("insights.today")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                StatCard(title: L("insights.listening"), value: duration(t.listenSeconds), systemImage: "headphones")
                StatCard(title: L("insights.level"), value: t.listenLevelDB.map { String(format: "%.0f dBFS", $0) } ?? "–",
                         systemImage: "speaker.wave.2", help: L("insights.level.help"))
                StatCard(title: L("insights.loud"), value: t.listenSeconds > 60 ? "\(Int((t.loudShare * 100).rounded())) %" : "–",
                         systemImage: "exclamationmark.triangle", help: L("insights.loud.help"),
                         warn: t.listenSeconds > 600 && t.loudShare > 0.25)
                StatCard(title: L("insights.talking"), value: duration(t.talkSeconds), systemImage: "waveform")
                StatCard(title: L("insights.noise"), value: t.noiseRemovedDB.map { String(format: "−%.0f dB", $0) } ?? "–",
                         systemImage: "waveform.badge.minus", help: L("insights.noise.help"))
                StatCard(title: L("insights.voice"), value: t.voiceLevelDB.map { String(format: "%.0f dBFS", $0) } ?? "–",
                         systemImage: "person.wave.2", help: L("insights.voice.help"))
            }
            if t.listenSeconds > 600 && t.loudShare > 0.25 {
                Label(L("insights.loudWarning"), systemImage: "ear.trianglebadge.exclamationmark")
                    .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Text(L("insights.week")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            WeekChart(days: insights.lastDays(7))
            HStack {
                Text(L("insights.private")).font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button(L("reset")) { confirmReset = true }.buttonStyle(.borderless).font(.caption)
                    .confirmationDialog(L("insights.reset.confirm"), isPresented: $confirmReset) {
                        Button(L("reset"), role: .destructive) { insights.reset() }
                    }
            }
        }
    }

    private func duration(_ s: Double) -> String {
        let m = Int(s / 60)
        return m >= 60 ? "\(m / 60) h " + String(format: "%02lld", m % 60) + " min" : "\(m) min"
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let systemImage: String
    var help: String = ""
    var warn = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: systemImage).font(.caption).foregroundStyle(warn ? Color.orange : Color.secondary)
            Text(value).font(.system(.callout, design: .rounded).weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        .help(help)
    }
}

struct WeekChart: View {
    let days: [DayStats]
    private func label(_ d: DayStats) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: d.day) else { return d.day }
        let o = DateFormatter(); o.setLocalizedDateFormatFromTemplate("EEE"); return o.string(from: date)
    }
    var body: some View {
        Chart {
            ForEach(days, id: \.day) { d in
                BarMark(x: .value("day", label(d)), y: .value("min", d.listenSeconds / 60))
                    .foregroundStyle(by: .value("kind", L("insights.listening")))
                    .position(by: .value("kind", "a"))
                BarMark(x: .value("day", label(d)), y: .value("min", d.talkSeconds / 60))
                    .foregroundStyle(by: .value("kind", L("insights.talking")))
                    .position(by: .value("kind", "b"))
            }
        }
        .chartForegroundStyleScale([L("insights.listening"): Color.accentColor, L("insights.talking"): Color.green])
        .chartYAxis { AxisMarks(position: .leading) { v in AxisGridLine(); AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m))") } } } }
        .chartLegend(position: .bottom, spacing: 4)
        .frame(height: 110)
        .font(.caption2)
    }
}
