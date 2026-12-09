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
                Segmented(selection: $page, options: [
                    (PopoverPage.controls.rawValue, L("page.controls"), "slider.horizontal.3"),
                    (PopoverPage.insights.rawValue, L("page.insights"), "chart.bar.xaxis"),
                ])
                if page == PopoverPage.insights.rawValue {
                    InsightsView()
                } else {
                    tiles
                    headphoneSection
                    if link.phase == .ready { HeadsetPopoverSection() }
                    micSection
                }
            }
            footer
        }
        .padding(14)
        .frame(width: 340)
        .tint(Theme.ink)
        .onAppear { meters.start(c) }
        .onDisappear { meters.stop() }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Earshot").font(.system(size: 14, weight: .semibold)).tracking(-0.2)
                HStack(spacing: 5) {
                    StatusDot(on: (c.state.connected && c.state.driverInstalled) || preview)
                    Text(statusLine).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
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
        Card(padding: 14) {
            HStack(alignment: .top, spacing: 12) {
                IconChip(systemImage: "puzzlepiece.extension", tone: .yellow, size: 30)
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("driver.missing.title")).font(.system(size: 13, weight: .semibold))
                    Text(L("driver.missing.body")).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button(installing ? L("driver.installing") : L("driver.install")) { install() }
                            .buttonStyle(.ink).disabled(installing)
                        if installing { ProgressView().controlSize(.small) }
                    }.padding(.top, 2)
                    if let e = installError { Text(e).font(.caption).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true) }
                }
            }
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
        HStack(spacing: 8) {
            QuickTile(title: c.micMuted ? L("tile.micOff") : L("tile.micOn"), systemImage: c.micMuted ? "mic.slash.fill" : "mic.fill",
                      on: !c.micMuted, alert: c.micMuted, help: L("tile.mic.help")) { c.setMicMuted(!c.micMuted) }
            QuickTile(title: L("tile.noise"), systemImage: "waveform.badge.minus", on: c.mic.nsOn && !c.micBypass,
                      help: L("mic.noiseSuppression")) { c.mic.nsOn.toggle() }
                .disabled(!c.noiseSuppressionAvailable)
            QuickTile(title: L("tile.sidetone"), systemImage: "ear", on: c.sidetone.enabled, help: L("sidetone.help")) { c.sidetone.enabled.toggle() }
            QuickTile(title: L("tile.eq"), systemImage: "slider.vertical.3", on: c.headphones.eqOn, help: L("eq.enable")) { c.headphones.eqOn.toggle() }
        }
    }

    private var headphoneSection: some View {
        PopCard(title: L("section.headphones")) {
            PopRow {
                Button { c.setHeadphoneMuted(!c.headphoneMuted) } label: {
                    IconChip(systemImage: c.headphoneMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", tone: c.headphoneMuted ? .red : .green, size: 24)
                }.buttonStyle(.plain).help(L("mute"))
                Slider(value: Binding(get: { Double(c.headphoneVolume) }, set: { c.setHeadphoneVolume(Float($0)) }), in: 0...1)
                ValueText("\(Int((c.headphoneVolume * 100).rounded())) %")
            }
            Hairline(inset: 48)
            PopRow {
                IconChip(systemImage: "slider.vertical.3", tone: .green, size: 24)
                Text(L("eq")).font(.system(size: 12.5))
                Spacer()
                ChoiceMenu(selection: eqPresetBinding, options: eqOptions).disabled(!c.headphones.eqOn)
            }
        }
    }

    private var eqOptions: [(String, String)] {
        var o = EQPresets.all.map { ($0.id, L($0.nameKey)) }
        if EQPresets.id(for: c.headphones.eqGainsDB) == nil { o.append(("custom", L("preset.custom"))) }
        return o
    }

    private var eqPresetBinding: Binding<String> {
        Binding(get: { EQPresets.id(for: c.headphones.eqGainsDB) ?? "custom" },
                set: { id in if let p = EQPresets.all.first(where: { $0.id == id }) { c.headphones.eqGainsDB = p.gains } })
    }

    private var micSection: some View {
        PopCard(title: L("section.mic")) {
            if c.micPermission == .denied {
                Text(L("mic.permissionDenied")).font(.caption).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.top, 10)
            }
            PopRow {
                IconChip(systemImage: c.micMuted ? "mic.slash.fill" : "mic.fill", tone: c.micMuted ? .red : .yellow, size: 24)
                VStack(spacing: 5) {
                    Slider(value: Binding(get: { Double(c.micVolume) }, set: { c.setMicVolume(Float($0)) }), in: 0...1)
                    LevelMeter(rms: meters.mic.outRms, peak: meters.mic.outPeak, height: 4)
                }
                ValueText("\(Int((c.micVolume * 100).rounded())) %")
            }
            Hairline(inset: 48)
            PopRow {
                IconChip(systemImage: "wand.and.stars", tone: .yellow, size: 24)
                Text(L("preset")).font(.system(size: 12.5))
                Spacer()
                ChoiceMenu(selection: micPresetBinding, options: micOptions)
            }
            Hairline(inset: 48)
            PopRow {
                IconChip(systemImage: "arrow.left.arrow.right", tone: .yellow, size: 24)
                Segmented(selection: $c.micBypass, options: [(true, L("ab.original"), nil), (false, L("ab.processed"), nil)])
                    .help(L("ab.help"))
            }
            if c.sidetone.enabled {
                Hairline(inset: 48)
                PopRow {
                    IconChip(systemImage: "ear", tone: .purple, size: 24).help(L("section.sidetone"))
                    Slider(value: Binding(get: { Double(c.sidetone.gainDB) }, set: { c.sidetone.gainDB = Float($0.rounded()) }), in: -40...6)
                    ValueText(String(format: "%.0f dB", c.sidetone.gainDB))
                }
            }
        }
    }

    private var micOptions: [(String, String)] {
        var o = MicPresets.all.map { ($0.id, L($0.nameKey)) }
        if MicPresets.id(for: c.mic) == nil { o.append(("custom", L("preset.custom"))) }
        return o
    }

    private var micPresetBinding: Binding<String> {
        Binding(get: { MicPresets.id(for: c.mic) ?? "custom" },
                set: { id in if let p = MicPresets.all.first(where: { $0.id == id }) { c.mic = p.settings } })
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if c.state.connected && c.state.driverInstalled && (!c.isDefaultOutput || !c.isDefaultInput) {
                Button(L("useAsDefault")) { c.useVirtualAsDefault() }.buttonStyle(.ink)
            } else if c.state.driverInstalled || preview {
                HStack(spacing: 3) { ForEach(Hotkey.micMuteKeys, id: \.self) { KeyCap(key: $0) } }
                Text(L("hotkey.short")).font(.system(size: 11)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            IconButton(systemImage: "gearshape", help: L("settings.title")) { openSettings(.general) }
            IconButton(systemImage: "power", help: L("quit")) { NSApp.terminate(nil) }
        }
        .padding(.top, 2)
    }
}

/// Card with an eyebrow title, used for each popover section.
struct PopCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: title).padding(.leading, 2)
            Card { content }
        }
    }
}

struct PopRow<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: 12) { content }.padding(.horizontal, 12).padding(.vertical, 8)
    }
}

struct ValueText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 40, alignment: .trailing)
    }
}

/// Toggle tile: ink when on, quiet card when off, red when the mic is muted.
struct QuickTile: View {
    let title: String
    let systemImage: String
    let on: Bool
    var alert = false
    var help: String = ""
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: systemImage).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(alert ? Tone.red.glyph : on ? Theme.onInk : Color.primary)
                    .frame(height: 16)
                Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(alert ? Tone.red.glyph : on ? Theme.onInk.opacity(0.85) : Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(alert ? Tone.red.fill : on ? Theme.ink : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(on && !alert ? .clear : Theme.line))
            .brightness(hover && on && !alert ? 0.06 : 0)
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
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
                RoundedRectangle(cornerRadius: 1).fill(i < lit ? Theme.live : Theme.line)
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
            Eyebrow(text: L("insights.today"))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                StatCard(title: L("insights.listening"), value: duration(t.listenSeconds), systemImage: "headphones", tone: .green)
                StatCard(title: L("insights.level"), value: t.listenLevelDB.map { String(format: "%.0f dBFS", $0) } ?? "–",
                         systemImage: "speaker.wave.2", tone: .green, help: L("insights.level.help"))
                StatCard(title: L("insights.loud"), value: t.listenSeconds > 60 ? "\(Int((t.loudShare * 100).rounded())) %" : "–",
                         systemImage: "exclamationmark.triangle", tone: .green, help: L("insights.loud.help"),
                         warn: t.listenSeconds > 600 && t.loudShare > 0.25)
                StatCard(title: L("insights.talking"), value: duration(t.talkSeconds), systemImage: "waveform", tone: .yellow)
                StatCard(title: L("insights.noise"), value: t.noiseRemovedDB.map { String(format: "−%.0f dB", $0) } ?? "–",
                         systemImage: "waveform.badge.minus", tone: .yellow, help: L("insights.noise.help"))
                StatCard(title: L("insights.voice"), value: t.voiceLevelDB.map { String(format: "%.0f dBFS", $0) } ?? "–",
                         systemImage: "person.wave.2", tone: .yellow, help: L("insights.voice.help"))
            }
            if t.listenSeconds > 600 && t.loudShare > 0.25 {
                HStack(alignment: .top, spacing: 10) {
                    IconChip(systemImage: "ear.trianglebadge.exclamationmark", tone: .yellow, size: 24)
                    Text(L("insights.loudWarning")).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Tone.yellow.fill))
            }
            Eyebrow(text: L("insights.week")).padding(.top, 2)
            Card(padding: 12) { WeekChart(days: insights.lastDays(7)) }
            HStack {
                Label(L("insights.private"), systemImage: "lock").font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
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
    var tone: Tone = .gray
    var help: String = ""
    var warn = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            IconChip(systemImage: systemImage, tone: warn ? .red : tone, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.system(size: 14, weight: .semibold)).tracking(-0.2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text(title).font(.system(size: 10.5)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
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
                    .position(by: .value("kind", "a")).cornerRadius(2)
                BarMark(x: .value("day", label(d)), y: .value("min", d.talkSeconds / 60))
                    .foregroundStyle(by: .value("kind", L("insights.talking")))
                    .position(by: .value("kind", "b")).cornerRadius(2)
            }
        }
        .chartForegroundStyleScale([L("insights.listening"): Theme.ink, L("insights.talking"): Color(light: 0xD6A43A, dark: 0xEBC56E)])
        .chartYAxis { AxisMarks(position: .leading) { v in AxisGridLine().foregroundStyle(Theme.line); AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m))") } } } }
        .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
        .chartLegend(position: .bottom, spacing: 6)
        .frame(height: 110)
        .font(.caption2)
    }
}
