// Menu bar popover: the everyday controls.
// SPDX-License-Identifier: MIT
import PulseCore
import SwiftUI

struct PopoverView: View {
    @EnvironmentObject var c: HeadsetController
    @StateObject private var meters = MeterModel()
    let openSettings: (SettingsTab) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if !c.state.driverInstalled {
                driverMissing
            } else {
                Divider()
                headphoneSection
                Divider()
                micSection
                Divider()
                sidetoneSection
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 320)
        .onAppear { meters.start(c) }
        .onDisappear { meters.stop() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "headphones").font(.system(size: 22))
                Circle().fill(c.state.connected ? Color.green : Color.secondary.opacity(0.5)).frame(width: 8, height: 8)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Pulse for Mac").font(.headline)
                Text(statusLine).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
        }
    }

    private var statusLine: String {
        if !c.state.driverInstalled { return L("status.driverMissing") }
        guard c.state.connected else { return L("status.disconnected") }
        var s = L("status.connected")
        if c.adapterInfo.outRate > 0 { s += " · \(Int(c.adapterInfo.outRate / 1000)) kHz" }
        if let e = c.lastError { s = e }
        else if !c.isDefaultOutput || !c.isDefaultInput { s += " · " + L("status.notDefault") }
        return s
    }

    private var driverMissing: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("driver.missing.title")).font(.subheadline.weight(.semibold))
            Text(L("driver.missing.body")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var headphoneSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: L("section.headphones"), systemImage: "headphones")
            HStack {
                Button { c.setHeadphoneMuted(!c.headphoneMuted) } label: {
                    Image(systemName: c.headphoneMuted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 18)
                }.buttonStyle(.borderless).help(L("mute"))
                Slider(value: Binding(get: { Double(c.headphoneVolume) }, set: { c.setHeadphoneVolume(Float($0)) }), in: 0...1)
                Text("\(Int((c.headphoneVolume * 100).rounded())) %").monospacedDigit().frame(width: 40, alignment: .trailing).foregroundStyle(.secondary)
            }
            HStack {
                Text(L("eq")).foregroundStyle(.secondary)
                Picker("", selection: eqPresetBinding) {
                    ForEach(EQPresets.all) { Text(L($0.nameKey)).tag($0.id) }
                    if EQPresets.id(for: c.headphones.eqGainsDB) == nil { Text(L("preset.custom")).tag("custom") }
                }.labelsHidden()
                Toggle(L("on"), isOn: $c.headphones.eqOn).toggleStyle(.switch).controlSize(.mini).labelsHidden()
            }
        }
    }

    private var eqPresetBinding: Binding<String> {
        Binding(get: { EQPresets.id(for: c.headphones.eqGainsDB) ?? "custom" },
                set: { id in if let p = EQPresets.all.first(where: { $0.id == id }) { c.headphones.eqGainsDB = p.gains } })
    }

    private var micSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle(text: L("section.mic"), systemImage: "mic")
                Spacer()
                if c.micPermission == .denied {
                    Text(L("mic.permissionDenied")).font(.caption).foregroundStyle(.orange)
                }
            }
            HStack {
                Button { c.setMicMuted(!c.micMuted) } label: {
                    Image(systemName: c.micMuted ? "mic.slash.fill" : "mic.fill").frame(width: 18)
                        .foregroundStyle(c.micMuted ? Color.red : Color.primary)
                }.buttonStyle(.borderless).help(L("mute"))
                Slider(value: Binding(get: { Double(c.micVolume) }, set: { c.setMicVolume(Float($0)) }), in: 0...1)
                Text("\(Int((c.micVolume * 100).rounded())) %").monospacedDigit().frame(width: 40, alignment: .trailing).foregroundStyle(.secondary)
            }
            LevelMeter(rms: meters.mic.outRms, peak: meters.mic.outPeak)
            HStack {
                Text(L("preset")).foregroundStyle(.secondary)
                Picker("", selection: micPresetBinding) {
                    ForEach(MicPresets.all) { Text(L($0.nameKey)).tag($0.id) }
                    if MicPresets.id(for: c.mic) == nil { Text(L("preset.custom")).tag("custom") }
                }.labelsHidden()
            }
            HStack {
                Toggle(L("mic.noiseSuppression"), isOn: $c.mic.nsOn).disabled(!c.noiseSuppressionAvailable)
                Spacer()
                Picker("", selection: $c.micBypass) {
                    Text("A " + L("ab.original")).tag(true)
                    Text("B " + L("ab.processed")).tag(false)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 150).help(L("ab.help"))
            }
        }
    }

    private var micPresetBinding: Binding<String> {
        Binding(get: { MicPresets.id(for: c.mic) ?? "custom" },
                set: { id in if let p = MicPresets.all.first(where: { $0.id == id }) { c.mic = p.settings } })
    }

    private var sidetoneSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $c.sidetone.enabled) { SectionTitle(text: L("section.sidetone"), systemImage: "ear") }
                .toggleStyle(.switch).controlSize(.small)
            if c.sidetone.enabled {
                HStack {
                    Image(systemName: "speaker.wave.1").foregroundStyle(.secondary).frame(width: 18)
                    Slider(value: Binding(get: { Double(c.sidetone.gainDB) }, set: { c.sidetone.gainDB = Float($0.rounded()) }), in: -40...6)
                    Text(String(format: "%.0f dB", c.sidetone.gainDB)).monospacedDigit().frame(width: 48, alignment: .trailing).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            if c.state.connected && c.state.driverInstalled && (!c.isDefaultOutput || !c.isDefaultInput) {
                Button(L("useAsDefault")) { c.useVirtualAsDefault() }
            }
            Spacer()
            Button { openSettings(.general) } label: { Image(systemName: "gearshape") }.help(L("settings.title"))
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help(L("quit"))
        }
        .buttonStyle(.borderless)
    }
}
