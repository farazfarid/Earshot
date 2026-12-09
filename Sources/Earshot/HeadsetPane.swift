// Headset control over the adapter's control channel: battery, hardware mic mute, volume, sidetone, EQ.
// SPDX-License-Identifier: MIT
import EarshotCore
import SwiftUI

enum HeadsetText {
    static let presetFallback = ["Standard", "Bass Boost", "Shooter"]

    static func presetName(_ link: AdapterLink, _ i: Int) -> String {
        if let n = link.headset.eqNames[i], !n.isEmpty { return n }
        if i < presetFallback.count { return presetFallback[i] }
        return L("headset.eq.custom", i - 2)
    }

    static func phase(_ p: AdapterLink.Phase) -> String {
        switch p {
        case .off: return L("headset.phase.off")
        case .noAdapter: return L("headset.phase.noAdapter")
        case .starting: return L("headset.phase.starting")
        case .waitingForHeadset: return L("headset.phase.waiting")
        case .connecting: return L("headset.phase.connecting")
        case .ready: return L("headset.phase.ready")
        case .failed: return L("headset.phase.failed")
        }
    }

    static func batterySymbol(_ pct: Int) -> String {
        switch pct {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

/// Battery pill for the popover header.
struct BatteryBadge: View {
    let percent: Int
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: HeadsetText.batterySymbol(percent)).font(.system(size: 11))
            Text("\(percent) %").font(.system(size: 11, weight: .medium).monospacedDigit())
        }
        .foregroundStyle(percent < 15 ? Tone.red.glyph : Theme.secondary)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(percent < 15 ? Tone.red.fill : Theme.well))
        .help(L("headset.battery"))
    }
}

/// Integer 0…15 slider that only sends when the step changes.
struct StepSlider: View {
    let value: Int?
    let range: ClosedRange<Int>
    let send: (Int) -> Void
    @State private var dragging: Double?
    var body: some View {
        Slider(value: Binding(get: { dragging ?? Double(value ?? range.lowerBound) },
                              set: { v in
                                  let n = Int(v.rounded())
                                  if n != Int((dragging ?? Double(value ?? -1)).rounded()) { send(n) }
                                  dragging = v
                              }),
               in: Double(range.lowerBound)...Double(range.upperBound),
               onEditingChanged: { editing in if !editing { dragging = nil } })
            .disabled(value == nil)
    }
}

/// Compact headset section in the popover (only while the headset is connected).
struct HeadsetPopoverSection: View {
    @EnvironmentObject var link: AdapterLink
    var body: some View {
        PopCard(title: L("tab.headset")) {
            PopRow {
                IconChip(systemImage: "dial.min", tone: .blue, size: 24)
                Text(L("headset.eq")).font(.system(size: 12.5)).lineLimit(1)
                Spacer()
                ChoiceMenu(selection: Binding(get: { link.headset.eqPreset ?? 0 }, set: { link.selectEQ($0) }),
                           options: (0..<6).map { ($0, HeadsetText.presetName(link, $0)) })
            }
            Hairline(inset: 48)
            PopRow {
                IconChip(systemImage: "ear", tone: .blue, size: 24).help(L("headset.sidetone"))
                StepSlider(value: link.headset.sidetone, range: 0...15) { link.setSidetone($0) }
                ValueText(link.headset.sidetone.map { $0 == 0 ? L("off") : "\($0)" } ?? "–")
            }
        }
    }
}

struct HeadsetPane: View {
    @EnvironmentObject var c: HeadsetController
    @EnvironmentObject var link: AdapterLink
    @AppStorage("headsetControl") private var enabled = true
    @State private var editPreset = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(tab: .headset)
            Card {
                HStack(spacing: 14) {
                    IconChip(systemImage: "headphones", tone: link.phase == .ready ? .blue : .gray, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(link.headset.name ?? L("tab.headset")).font(.system(size: 15, weight: .semibold))
                        HStack(spacing: 6) {
                            StatusDot(on: link.phase == .ready)
                            Text(HeadsetText.phase(link.phase)).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        }
                    }
                    Spacer()
                    if let b = link.headset.battery { BatteryBadge(percent: b).scaleEffect(1.1) }
                }
                .padding(16)
                Hairline()
                ToggleRow(icon: "cable.connector", tone: .blue, title: L("headset.enable"), subtitle: L("headset.enable.help"),
                          isOn: Binding(get: { enabled }, set: { enabled = $0; link.enabled = $0 }))
                if case .failed = link.phase {
                    Hairline()
                    Label(L("headset.failed.help"), systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11.5)).foregroundStyle(Tone.red.glyph).fixedSize(horizontal: false, vertical: true).padding(14)
                }
            }
            if link.phase == .ready { controls }
        }
    }

    @ViewBuilder private var controls: some View {
        SettingsSection(title: L("headset.section.controls"), footer: L("headset.sidetone.help")) {
            ToggleRow(icon: "mic.slash", tone: .red, title: L("headset.micMute"), subtitle: L("headset.micMute.help"),
                      isOn: Binding(get: { link.headset.micMuted ?? false }, set: { c.setMicMuted($0); link.setMicMuted($0) }))
            Hairline(inset: 52)
            row("speaker.wave.2", L("headset.volume"), value: link.headset.volume, label: { "\($0) / 15" }) { link.setVolume($0) }
            Hairline(inset: 52)
            row("ear", L("headset.sidetone"), value: link.headset.sidetone, label: { $0 == 0 ? L("off") : "\($0) / 15" }) { link.setSidetone($0) }
        }
        SettingsSection(title: L("headset.eq"), footer: L("headset.eq.help")) {
            SettingRow(icon: "dial.min", tone: .blue, title: L("headset.eq.active")) {
                ChoiceMenu(selection: Binding(get: { link.headset.eqPreset ?? 0 }, set: { link.selectEQ($0) }),
                           options: (0..<6).map { ($0, HeadsetText.presetName(link, $0)) })
            }
            Hairline()
            VStack(spacing: 14) {
                Segmented(selection: $editPreset, options: AdapterLink.customPresets.map { ($0, HeadsetText.presetName(link, $0), nil) })
                bands
                HStack(spacing: 8) {
                    Spacer()
                    Button(L("reset")) { link.setEQGains(preset: editPreset, [0, 0, 0, 0, 0]) }.buttonStyle(.outline)
                    Button(L("headset.eq.use", HeadsetText.presetName(link, editPreset))) { link.selectEQ(editPreset) }
                        .buttonStyle(.ink).disabled(link.headset.eqPreset == editPreset)
                }
            }
            .padding(14)
        }
    }

    private var bands: some View {
        let names = ["Bass", "Low", "Mid", "High", "Treble"].map { L("headset.band." + $0.lowercased()) }
        let gains = link.headset.eqGains[editPreset] ?? [0, 0, 0, 0, 0]
        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(0..<5, id: \.self) { i in
                VStack(spacing: 6) {
                    Text(String(format: "%+d", gains[i])).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Theme.secondary)
                    BandSlider(value: gains[i]) { v in
                        var g = gains; g[i] = v
                        link.setEQGains(preset: editPreset, g)
                    }.frame(width: 22, height: 130)
                    Text(names[i]).font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
                }.frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.well))
        .disabled(link.headset.eqGains[editPreset] == nil)
    }

    private func row(_ icon: String, _ title: String, value: Int?, label: @escaping (Int) -> String, send: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 12) {
            IconChip(systemImage: icon, tone: .blue)
            Text(title).font(.system(size: 13)).frame(width: 150, alignment: .leading)
            StepSlider(value: value, range: 0...15, send: send)
            Text(value.map(label) ?? "–").font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 72, alignment: .trailing)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }
}

/// −6…+6 dB band. Sends once when the drag ends, as the PS Link app does.
struct BandSlider: View {
    let value: Int
    let send: (Int) -> Void
    @State private var drag: Float?
    var body: some View {
        VerticalSlider(value: Binding(get: { drag ?? Float(value) }, set: { drag = $0 }), range: -6...6, onEnd: {
            if let d = drag { let n = Int(d.rounded()); if n != value { send(n) } }
            drag = nil
        }, onReset: { if value != 0 { send(0) } })
    }
}
