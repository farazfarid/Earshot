// Shared SwiftUI components.
// SPDX-License-Identifier: MIT
import CEarshotDSP
import EarshotCore
import SwiftUI

/// Horizontal level meter in dBFS (-60 … 0) with peak marker.
struct LevelMeter: View {
    var rms: Float
    var peak: Float
    var height: CGFloat = 6
    private func pos(_ lin: Float) -> CGFloat {
        let db = lin > 1e-6 ? 20 * log10(lin) : -100
        return CGFloat(max(0, min(1, (db + 60) / 60)))
    }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height / 2).fill(Color.primary.opacity(0.08))
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(LinearGradient(colors: [.green, .green, .yellow, .red], startPoint: .leading, endPoint: .trailing))
                    .mask(alignment: .leading) { Rectangle().frame(width: g.size.width * pos(rms)) }
                Rectangle().fill(Color.primary.opacity(0.7)).frame(width: 2).offset(x: max(0, g.size.width * pos(peak) - 2))
            }
        }
        .frame(height: height)
        .accessibilityLabel(Text(String(format: "%.0f dBFS", rms > 1e-6 ? 20 * log10(rms) : -100)))
    }
}

/// Polls meters at ~25 Hz while visible.
final class MeterModel: ObservableObject {
    @Published var mic = es_mic_meters()
    @Published var out = es_out_meters()
    private var timer: Timer?
    private weak var controller: HeadsetController?
    private var peakHold: Float = 0

    func start(_ c: HeadsetController) {
        controller = c
        c.meterClients += 1
        timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            guard let self, let c = self.controller else { return }
            var m = c.micMeters()
            // gentle peak decay for readability
            self.peakHold = max(m.outPeak, self.peakHold * 0.93)
            m.outPeak = self.peakHold
            self.mic = m
            self.out = c.outMeters()
        }
    }
    func stop() {
        timer?.invalidate(); timer = nil
        if let c = controller { c.meterClients = max(0, c.meterClients - 1) }
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    var step: Float = 0.5
    var format: (Float) -> String = { String(format: "%.1f dB", $0) }
    var body: some View {
        HStack {
            Text(title).frame(width: 150, alignment: .leading)
            Slider(value: Binding(get: { Double(value) }, set: { value = Float(($0 / Double(step)).rounded()) * step }),
                   in: Double(range.lowerBound)...Double(range.upperBound))
            Text(format(value)).monospacedDigit().frame(width: 70, alignment: .trailing).foregroundStyle(.secondary)
        }
    }
}

struct SectionTitle: View {
    let text: String
    var systemImage: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            if let s = systemImage { Image(systemName: s).foregroundStyle(.secondary) }
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
        }
    }
}

extension Float {
    var dbString: String { String(format: "%+.1f dB", self) }
}
