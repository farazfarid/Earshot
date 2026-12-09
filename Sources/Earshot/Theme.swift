// Earshot's visual language, shared with the website: warm monochrome, ink accents, hairline cards,
// soft pastel icon chips. Light and dark variants for every token.
// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI

extension Color {
    /// A colour that follows the current appearance.
    init(light: UInt32, dark: UInt32, alpha: CGFloat = 1, darkAlpha: CGFloat? = nil) {
        func c(_ h: UInt32, _ a: CGFloat) -> NSColor {
            NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
        }
        self.init(nsColor: NSColor(name: nil) { ap in
            ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c(dark, darkAlpha ?? alpha) : c(light, alpha)
        })
    }
}

enum Theme {
    /// Primary ink: near-black in light mode, warm off-white in dark mode. Used for "on" states and accents.
    static let ink = Color(light: 0x111111, dark: 0xF2F1EE)
    /// Text/glyph colour on top of `ink`.
    static let onInk = Color(light: 0xFFFFFF, dark: 0x111111)
    static let secondary = Color(light: 0x787774, dark: 0x9B9A97)
    static let canvas = Color(light: 0xF7F6F3, dark: 0x1C1C1E)
    static let card = Color(light: 0xFFFFFF, dark: 0xFFFFFF, alpha: 1, darkAlpha: 0.055)
    static let well = Color(light: 0x111111, dark: 0xFFFFFF, alpha: 0.045, darkAlpha: 0.07)
    static let line = Color(light: 0x111111, dark: 0xFFFFFF, alpha: 0.085, darkAlpha: 0.1)
    static let live = Color(light: 0x2E9E5B, dark: 0x4CC97F)
    static let warn = Color(light: 0xB25E09, dark: 0xF0A050)
    static let danger = Color(light: 0xC23B36, dark: 0xF07B74)
    static let radius: CGFloat = 12
}

/// Soft pastel tones from the website's tags.
enum Tone {
    case blue, green, yellow, red, purple, gray, ink
    var fill: Color {
        switch self {
        case .blue: return Color(light: 0xE1F3FE, dark: 0x4FA3DB, darkAlpha: 0.2)
        case .green: return Color(light: 0xEDF3EC, dark: 0x5DB46A, darkAlpha: 0.2)
        case .yellow: return Color(light: 0xFBF3DB, dark: 0xD6A43A, darkAlpha: 0.2)
        case .red: return Color(light: 0xFDEBEC, dark: 0xE0625C, darkAlpha: 0.2)
        case .purple: return Color(light: 0xF1EBFB, dark: 0x9C7BE0, darkAlpha: 0.22)
        case .gray: return Color(light: 0xF1F0ED, dark: 0xFFFFFF, darkAlpha: 0.08)
        case .ink: return Theme.ink
        }
    }
    var glyph: Color {
        switch self {
        case .blue: return Color(light: 0x1F6C9F, dark: 0x8CCBF5)
        case .green: return Color(light: 0x346538, dark: 0x93D49B)
        case .yellow: return Color(light: 0x956400, dark: 0xEBC56E)
        case .red: return Color(light: 0x9F2F2D, dark: 0xF39A95)
        case .purple: return Color(light: 0x5B3FA0, dark: 0xC3ADF2)
        case .gray: return Color(light: 0x5F5E5B, dark: 0xC9C8C4)
        case .ink: return Theme.onInk
        }
    }
}

/// Rounded square with a pastel fill and an SF Symbol.
struct IconChip: View {
    let systemImage: String
    var tone: Tone = .gray
    var size: CGFloat = 26
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(tone.fill)
            .overlay(Image(systemName: systemImage).font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(tone.glyph))
            .frame(width: size, height: size)
    }
}

/// White card with a hairline border; rows inside are separated by hairlines.
struct Card<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.line))
    }
}

struct Hairline: View {
    var inset: CGFloat = 0
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, inset) }
}

/// Small uppercase label above a card, like the website's eyebrows.
struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.secondary)
    }
}

/// A titled group of rows in the settings window.
struct SettingsSection<Content: View>: View {
    let title: String
    var footer: String? = nil
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: title).padding(.leading, 4)
            Card { content }
            if let footer {
                Text(footer).font(.caption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            }
        }
    }
}

/// One row: optional icon chip, title + subtitle, trailing control.
struct SettingRow<Trailing: View>: View {
    var icon: String? = nil
    var tone: Tone = .gray
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let trailing: Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let icon { IconChip(systemImage: icon, tone: tone) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let subtitle {
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

extension SettingRow where Trailing == EmptyView {
    init(icon: String? = nil, tone: Tone = .gray, title: String, subtitle: String? = nil) {
        self.init(icon: icon, tone: tone, title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Row with a trailing switch.
struct ToggleRow: View {
    var icon: String? = nil
    var tone: Tone = .gray
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var body: some View {
        SettingRow(icon: icon, tone: tone, title: title, subtitle: subtitle) {
            Toggle("", isOn: $isOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }
}

/// Row with a full-width slider and value label under the title.
struct SliderRow: View {
    var icon: String? = nil
    var tone: Tone = .gray
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    var step: Float = 0.5
    var format: (Float) -> String = { String(format: "%.1f dB", $0) }
    var indent: Bool = false
    var body: some View {
        HStack(spacing: 12) {
            if let icon { IconChip(systemImage: icon, tone: tone) }
            Text(title).font(.system(size: 12.5)).foregroundStyle(indent ? Theme.secondary : Color.primary).frame(width: 150, alignment: .leading)
            Slider(value: Binding(get: { Double(value) }, set: { value = Float(($0 / Double(step)).rounded()) * step }),
                   in: Double(range.lowerBound)...Double(range.upperBound))
            Text(format(value)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 72, alignment: .trailing)
        }
        .padding(.leading, indent ? 52 : 14).padding(.trailing, 14).padding(.vertical, indent ? 6 : 9)
    }
}

/// Large pane header: icon chip, title, one-line description.
struct PaneHeader: View {
    let tab: SettingsTab
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            IconChip(systemImage: tab.icon, tone: tab.tone, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.title).font(.system(size: 20, weight: .semibold)).tracking(-0.3)
                Text(L("tab.\(tab.rawValue).subtitle")).font(.system(size: 12.5)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.bottom, 4)
    }
}

/// Two- or three-way segmented control in the website's style (well + raised white segment).
struct Segmented<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String, String?)]   // value, title, optional SF Symbol
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let (v, title, icon) = options[i]
                let on = v == selection
                Button { withAnimation(.easeOut(duration: 0.15)) { selection = v } } label: {
                    HStack(spacing: 5) {
                        if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                        Text(title).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1)
                    }
                    .foregroundStyle(on ? Color.primary : Theme.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Theme.card : .clear)
                        .shadow(color: .black.opacity(on ? 0.08 : 0), radius: 1.5, y: 0.5))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(on ? Theme.line : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.well))
    }
}

/// Keyboard key like the website's kbd.
struct KeyCap: View {
    let key: String
    var body: some View {
        Text(key).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.secondary)
            .frame(minWidth: 18).padding(.vertical, 2).padding(.horizontal, 3)
            .background(RoundedRectangle(cornerRadius: 4).fill(Theme.well))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line))
    }
}

/// Small round icon button (popover footer, inline actions).
struct IconButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 12, weight: .medium)).foregroundStyle(hover ? Color.primary : Theme.secondary)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Theme.well : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(Text(help))
        .onHover { hover = $0 }
    }
}

/// Status pill: coloured dot + text.
struct StatusDot: View {
    let on: Bool
    var body: some View {
        Circle().fill(on ? Theme.live : Theme.secondary.opacity(0.5)).frame(width: 7, height: 7)
            .overlay(Circle().stroke(on ? Theme.live.opacity(0.25) : .clear, lineWidth: 3))
    }
}

/// Primary (ink) and secondary (outlined) buttons from the website.
struct InkButtonStyle: ButtonStyle {
    var prominent = true
    func makeBody(configuration: Configuration) -> some View {
        InkButtonBody(configuration: configuration, prominent: prominent)
    }
}

private struct InkButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(prominent ? Theme.onInk : Color.primary)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(prominent ? Theme.ink : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(prominent ? .clear : Theme.line))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.45)
    }
}

extension ButtonStyle where Self == InkButtonStyle {
    static var ink: InkButtonStyle { InkButtonStyle() }
    static var outline: InkButtonStyle { InkButtonStyle(prominent: false) }
}

/// Compact menu that shows the chosen option's title and a check next to it in the list.
struct ChoiceMenu<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]
    var body: some View {
        Menu {
            Picker("", selection: $selection) {
                ForEach(options.indices, id: \.self) { i in Text(options[i].1).tag(options[i].0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            Text(options.first(where: { $0.0 == selection })?.1 ?? "–")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .font(.system(size: 12.5))
    }
}
