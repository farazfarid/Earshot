// Listening and microphone statistics per day, computed from the DSP's cumulative counters.
// Everything stays on this Mac (UserDefaults); nothing is sent anywhere.
// SPDX-License-Identifier: MIT
import CEarshotDSP
import Foundation

public struct DayStats: Codable, Equatable {
    public var day: String                    // yyyy-MM-dd (local)
    public var listenSeconds = 0.0            // something audible was playing
    public var listenSumSq = 0.0, listenFrames = 0.0
    public var loudSeconds = 0.0              // output above −12 dBFS RMS
    public var outLimiterSeconds = 0.0
    public var micSeconds = 0.0               // mic chain running
    public var talkSeconds = 0.0
    public var pauseInSq = 0.0, pauseOutSq = 0.0, pauseFrames = 0.0
    public var voiceOutSq = 0.0, voiceFrames = 0.0
    public var micLimiterSeconds = 0.0

    public init(day: String) { self.day = day }

    /// Average output level while something played, dBFS RMS.
    public var listenLevelDB: Double? { listenFrames > 0 && listenSumSq > 0 ? 10 * log10(listenSumSq / listenFrames) : nil }
    /// How much quieter the pauses between your words are after processing (noise removed), dB.
    public var noiseRemovedDB: Double? {
        guard pauseFrames > 48000, pauseInSq > 0 else { return nil }
        return 10 * log10(pauseInSq / max(pauseOutSq, pauseInSq * 1e-9))
    }
    /// Level of your voice as others hear it, dBFS RMS.
    public var voiceLevelDB: Double? { voiceFrames > 24000 && voiceOutSq > 0 ? 10 * log10(voiceOutSq / voiceFrames) : nil }
    public var loudShare: Double { listenSeconds > 0 ? loudSeconds / listenSeconds : 0 }
}

public final class Insights: ObservableObject {
    @Published public private(set) var today: DayStats
    @Published public private(set) var history: [DayStats] = []   // oldest first, today included

    private weak var controller: HeadsetController?
    private var timer: Timer?
    private var lastMic: es_mic_meters?
    private var lastOut: es_out_meters?
    private let defaults: UserDefaults
    private var ticks = 0

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = (defaults.data(forKey: "insights").flatMap { try? JSONDecoder().decode([DayStats].self, from: $0) }) ?? []
        let key = Insights.dayKey(Date())
        today = saved.first { $0.day == key } ?? DayStats(day: key)
        history = saved.filter { $0.day != key } + [today]
    }

    /// Example data for screenshots (snapshot mode only, never saved).
    public func loadDemo() {
        let mins: [(Double, Double)] = [(95, 22), (140, 41), (60, 8), (185, 55), (120, 30), (210, 64), (132, 37)]
        history = lastDays(7).enumerated().map { i, d in
            var s = DayStats(day: d.day)
            s.listenSeconds = mins[i].0 * 60; s.talkSeconds = mins[i].1 * 60
            s.listenFrames = s.listenSeconds * 48000; s.listenSumSq = s.listenFrames * 0.0079   // −21 dBFS
            s.loudSeconds = s.listenSeconds * 0.08
            s.pauseFrames = 600 * 48000; s.pauseInSq = s.pauseFrames * 1e-5; s.pauseOutSq = s.pauseFrames * 1e-5 / 1700  // −32 dB
            s.voiceFrames = s.talkSeconds * 48000; s.voiceOutSq = s.voiceFrames * 0.0095        // −20 dBFS
            return s
        }
        today = history.last!
    }

    public func start(_ c: HeadsetController) {
        controller = c
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    public func stop() { timer?.invalidate(); timer = nil; save() }

    public func reset() {
        today = DayStats(day: today.day)
        history = [today]
        save()
    }

    static func dayKey(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f.string(from: d)
    }

    private func tick() {
        guard let c = controller else { return }
        let key = Insights.dayKey(Date())
        if key != today.day { save(); today = DayStats(day: key) }
        var t = today

        if c.outputRunning {
            let m = c.outMeters()
            if let o = lastOut, m.totFrames >= o.totFrames {
                let rate = c.adapterInfo.outRate > 0 ? c.adapterInfo.outRate : 48000
                let aud = m.audibleFrames - o.audibleFrames
                t.listenSeconds += aud / rate
                if aud > 0 { t.listenSumSq += m.sumSq - o.sumSq; t.listenFrames += aud }
                t.loudSeconds += (m.loudFrames - o.loudFrames) / rate
                t.outLimiterSeconds += (m.limFrames - o.limFrames) / rate
            }
            lastOut = m
        } else { lastOut = nil }

        if c.micRunning {
            let m = c.micMeters()
            if let o = lastMic, m.totFrames >= o.totFrames {
                let rate = 48000.0
                t.micSeconds += (m.totFrames - o.totFrames) / rate
                t.talkSeconds += (m.voiceFrames - o.voiceFrames) / rate
                t.pauseInSq += m.pauseInSq - o.pauseInSq
                t.pauseOutSq += m.pauseOutSq - o.pauseOutSq
                t.pauseFrames += m.pauseFrames - o.pauseFrames
                t.voiceOutSq += m.voiceOutSq - o.voiceOutSq
                t.voiceFrames += m.voiceFrames - o.voiceFrames
                t.micLimiterSeconds += (m.limFrames - o.limFrames) / rate
            }
            lastMic = m
        } else { lastMic = nil }

        if t != today {
            today = t
            if let i = history.firstIndex(where: { $0.day == t.day }) { history[i] = t } else { history.append(t) }
        }
        ticks += 1
        if ticks % 30 == 0 { save() }
    }

    public func save() {
        var all = history.filter { $0.day != today.day } + [today]
        all.sort { $0.day < $1.day }
        all = Array(all.suffix(30))
        history = all
        if let d = try? JSONEncoder().encode(all) { defaults.set(d, forKey: "insights") }
    }

    /// The last `n` days including today, missing days filled with zeros.
    public func lastDays(_ n: Int) -> [DayStats] {
        let cal = Calendar.current
        return (0..<n).reversed().map { back in
            let key = Insights.dayKey(cal.date(byAdding: .day, value: -back, to: Date())!)
            return history.first { $0.day == key } ?? DayStats(day: key)
        }
    }
}
