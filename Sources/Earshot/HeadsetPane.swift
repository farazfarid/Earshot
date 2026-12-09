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

/// Battery badge for the popover header.
struct BatteryBadge: View {
    let percent: Int
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: HeadsetText.batterySymbol(percent))
            Text("\(percent) %").monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(percent < 15 ? Color.orange : Color.secondary)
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
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("tab.headset")).foregroundStyle(.secondary).lineLimit(1).fixedSize().frame(minWidth: 52, alignment: .leading)
                    .help(L("headset.eq"))
                Picker("", selection: Binding(get: { link.headset.eqPreset ?? 0 }, set: { link.selectEQ($0) })) {
                    ForEach(0..<6, id: \.self) { Text(HeadsetText.presetName(link, $0)).tag($0) }
                }.labelsHidden()
            }
            HStack {
                Image(systemName: "ear").foregroundStyle(.secondary).frame(width: 18).help(L("headset.sidetone"))
                StepSlider(value: link.headset.sidetone, range: 0...15) { link.setSidetone($0) }
                Text(link.headset.sidetone.map { $0 == 0 ? L("off") : "\($0)" } ?? "–")
                    .monospacedDigit().frame(width: 40, alignment: .trailing).foregroundStyle(.secondary)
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
        VStack(alignment: .leading, spacing: 14) {
            Text(L("tab.headset")).font(.title2.bold())
            Toggle(L("headset.enable"), isOn: Binding(get: { enabled }, set: { enabled = $0; link.enabled = $0 }))
            Text(L("headset.enable.help")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Circle().fill(link.phase == .ready ? Color.green : Color.secondary.opacity(0.5)).frame(width: 8, height: 8)
                Text(link.headset.name.map { "\($0) · " + HeadsetText.phase(link.phase) } ?? HeadsetText.phase(link.phase))
                Spacer()
                if let b = link.headset.battery { BatteryBadge(percent: b).font(.body) }
            }
            if case .failed = link.phase {
                Text(L("headset.failed.help")).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if link.phase == .ready {
                controls
            }
        }
    }

    @ViewBuilder private var controls: some View {
        Divider()
        Toggle(L("headset.micMute"), isOn: Binding(get: { link.headset.micMuted ?? false }, set: { c.setMicMuted($0); link.setMicMuted($0) }))
        Text(L("headset.micMute.help")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        row(L("headset.volume"), value: link.headset.volume, label: { "\($0) / 15" }) { link.setVolume($0) }
        row(L("headset.sidetone"), value: link.headset.sidetone, label: { $0 == 0 ? L("off") : "\($0) / 15" }) { link.setSidetone($0) }
        Text(L("headset.sidetone.help")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Divider()
        HStack {
            Text(L("headset.eq")).font(.headline)
            Spacer()
            Picker(L("preset"), selection: Binding(get: { link.headset.eqPreset ?? 0 }, set: { link.selectEQ($0) })) {
                ForEach(0..<6, id: \.self) { Text(HeadsetText.presetName(link, $0)).tag($0) }
            }.frame(width: 240)
        }
        Text(L("headset.eq.help")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Picker("", selection: $editPreset) {
            ForEach(AdapterLink.customPresets, id: \.self) { Text(HeadsetText.presetName(link, $0)).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().frame(width: 360)
        bands
        HStack {
            Button(L("headset.eq.use", HeadsetText.presetName(link, editPreset))) { link.selectEQ(editPreset) }
                .disabled(link.headset.eqPreset == editPreset)
            Button(L("reset")) { link.setEQGains(preset: editPreset, [0, 0, 0, 0, 0]) }
        }
    }

    private var bands: some View {
        let names = ["Bass", "Low", "Mid", "High", "Treble"].map { L("headset.band." + $0.lowercased()) }
        let gains = link.headset.eqGains[editPreset] ?? [0, 0, 0, 0, 0]
        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(0..<5, id: \.self) { i in
                VStack(spacing: 4) {
                    Text(String(format: "%+d", gains[i])).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                    BandSlider(value: gains[i]) { v in
                        var g = gains; g[i] = v
                        link.setEQGains(preset: editPreset, g)
                    }.frame(width: 22, height: 130)
                    Text(names[i]).font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: 420)
        .disabled(link.headset.eqGains[editPreset] == nil)
    }

    private func row(_ title: String, value: Int?, label: @escaping (Int) -> String, send: @escaping (Int) -> Void) -> some View {
        HStack {
            Text(title).frame(width: 150, alignment: .leading)
            StepSlider(value: value, range: 0...15, send: send)
            Text(value.map(label) ?? "–").monospacedDigit().frame(width: 70, alignment: .trailing).foregroundStyle(.secondary)
        }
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
