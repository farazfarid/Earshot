// Settings models (Codable, persisted in UserDefaults) and presets.
// SPDX-License-Identifier: MIT
import CEarshotDSP
import Foundation

// MARK: - Microphone

public struct MicSettings: Codable, Equatable {
    public var inputGainDB: Float = 0
    public var hpfOn = true, hpfHz: Float = 80
    public var nsOn = true, nsStrength: Float = 0.85
    public var gateOn = true, gateThresholdDB: Float = -50, gateRangeDB: Float = 24, gateUseVAD = true
    public var agcOn = true, agcTargetDB: Float = -20, agcMaxGainDB: Float = 15
    public var compOn = true, compThresholdDB: Float = -24, compRatio: Float = 3, compAttackMs: Float = 8, compReleaseMs: Float = 160, compMakeupDB: Float = 3
    public var deessOn = true, deessFreqHz: Float = 6500, deessThresholdDB: Float = -30, deessMaxReductionDB: Float = 8
    public var eqOn = true, eqLowHz: Float = 160, eqLowDB: Float = -1.5, eqPresenceHz: Float = 3500, eqPresenceDB: Float = 2.5, eqAirHz: Float = 10000, eqAirDB: Float = 1.5
    public var limiterOn = true, limiterCeilingDB: Float = -1
    public var outputGainDB: Float = 0

    public init() {}

    public func cParams(bypass: Bool) -> es_mic_params {
        var p = es_mic_params()
        p.bypass = bypass ? 1 : 0
        p.inputGainDB = inputGainDB
        p.hpfOn = hpfOn ? 1 : 0; p.hpfHz = hpfHz
        p.nsOn = nsOn ? 1 : 0; p.nsStrength = nsStrength
        p.gateOn = gateOn ? 1 : 0; p.gateThresholdDB = gateThresholdDB; p.gateRangeDB = gateRangeDB; p.gateUseVAD = gateUseVAD ? 1 : 0
        p.agcOn = agcOn ? 1 : 0; p.agcTargetDB = agcTargetDB; p.agcMaxGainDB = agcMaxGainDB
        p.compOn = compOn ? 1 : 0; p.compThresholdDB = compThresholdDB; p.compRatio = compRatio
        p.compAttackMs = compAttackMs; p.compReleaseMs = compReleaseMs; p.compMakeupDB = compMakeupDB
        p.deessOn = deessOn ? 1 : 0; p.deessFreqHz = deessFreqHz; p.deessThresholdDB = deessThresholdDB; p.deessMaxReductionDB = deessMaxReductionDB
        p.eqOn = eqOn ? 1 : 0; p.eqLowHz = eqLowHz; p.eqLowDB = eqLowDB; p.eqPresenceHz = eqPresenceHz
        p.eqPresenceDB = eqPresenceDB; p.eqAirHz = eqAirHz; p.eqAirDB = eqAirDB
        p.limiterOn = limiterOn ? 1 : 0; p.limiterCeilingDB = limiterCeilingDB
        p.outputGainDB = outputGainDB
        return p
    }
}

public struct MicPreset: Identifiable, Equatable {
    public let id: String
    public let nameKey: String      // localization key
    public let settings: MicSettings
}

public enum MicPresets {
    /// Party chat on console-style voice apps: strong noise removal, firm gate, even level.
    public static var partyChat: MicSettings {
        var s = MicSettings()
        s.nsStrength = 1.0; s.gateThresholdDB = -45; s.gateRangeDB = 30
        s.agcTargetDB = -18; s.agcMaxGainDB = 18
        s.compThresholdDB = -26; s.compRatio = 4; s.compMakeupDB = 4
        s.eqPresenceDB = 3.5; s.eqAirDB = 1
        return s
    }
    /// Discord / calls: natural, a little less aggressive, keeps breaths and room low.
    public static var calls: MicSettings { MicSettings() }
    /// Neutral: only cleans what the hardware cannot (rumble, peaks). No coloration.
    public static var neutral: MicSettings {
        var s = MicSettings()
        s.nsOn = false; s.gateOn = false; s.agcOn = false; s.deessOn = false; s.eqOn = false
        s.compOn = false
        return s
    }
    /// Streaming / recording: broadcast-like, warmer, more compression.
    public static var streaming: MicSettings {
        var s = MicSettings()
        s.nsStrength = 0.9; s.gateThresholdDB = -48; s.gateRangeDB = 18
        s.agcTargetDB = -16; s.compThresholdDB = -22; s.compRatio = 3.5; s.compMakeupDB = 4
        s.eqLowHz = 140; s.eqLowDB = 1.5; s.eqPresenceDB = 3; s.eqAirDB = 2.5
        s.deessThresholdDB = -32
        return s
    }

    public static let all: [MicPreset] = [
        MicPreset(id: "party", nameKey: "preset.mic.party", settings: partyChat),
        MicPreset(id: "calls", nameKey: "preset.mic.calls", settings: calls),
        MicPreset(id: "neutral", nameKey: "preset.mic.neutral", settings: neutral),
        MicPreset(id: "streaming", nameKey: "preset.mic.streaming", settings: streaming),
    ]
    public static func id(for s: MicSettings) -> String? { all.first { $0.settings == s }?.id }
}

// MARK: - Headphones

public struct HeadphoneSettings: Codable, Equatable {
    public var preampDB: Float = 0
    public var eqOn = true
    public var eqGainsDB: [Float] = Array(repeating: 0, count: Int(ES_EQ_BANDS))
    public var crossfeedOn = false, crossfeedFeedDB: Float = 6, crossfeedCutHz: Float = 700
    public var balance: Float = 0
    public var mono = false
    public var limiterOn = true, limiterCeilingDB: Float = -0.3

    public init() {}

    public func cParams(sidetone: SidetoneSettings) -> es_out_params {
        var p = es_out_params()
        p.preampDB = preampDB
        p.eqOn = eqOn ? 1 : 0
        withUnsafeMutableBytes(of: &p.eqGainsDB) { raw in
            let b = raw.bindMemory(to: Float.self)
            for i in 0..<min(b.count, eqGainsDB.count) { b[i] = eqGainsDB[i] }
        }
        p.crossfeedOn = crossfeedOn ? 1 : 0; p.crossfeedFeedDB = crossfeedFeedDB; p.crossfeedCutHz = crossfeedCutHz
        p.balance = balance; p.mono = mono ? 1 : 0
        p.limiterOn = limiterOn ? 1 : 0; p.limiterCeilingDB = limiterCeilingDB
        p.sidetoneOn = sidetone.enabled ? 1 : 0; p.sidetoneGainDB = sidetone.gainDB
        return p
    }

    public static let frequencies: [Float] = withUnsafeBytes(of: es_eq_frequencies) { Array($0.bindMemory(to: Float.self)) }
}

public struct EQPreset: Identifiable, Equatable {
    public let id: String
    public let nameKey: String
    public let gains: [Float]
}

public enum EQPresets {
    //                           31   62  125  250  500   1k   2k   4k   8k  16k
    public static let all: [EQPreset] = [
        EQPreset(id: "flat", nameKey: "preset.eq.flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "bass", nameKey: "preset.eq.bass", gains: [6, 5, 3, 1, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "fps", nameKey: "preset.eq.fps", gains: [-3, -2, -1, 0, 0, 1, 3, 4, 2, 0]),
        EQPreset(id: "music", nameKey: "preset.eq.music", gains: [4, 3, 1, 0, -1, -1, 0, 2, 3, 3]),
        EQPreset(id: "movies", nameKey: "preset.eq.movies", gains: [5, 4, 2, 0, 0, 1, 2, 1, 1, 0]),
        EQPreset(id: "voice", nameKey: "preset.eq.voice", gains: [-4, -3, -1, 0, 1, 2, 3, 2, 0, -1]),
        EQPreset(id: "treble", nameKey: "preset.eq.treble", gains: [0, 0, 0, 0, 0, 0, 1, 3, 4, 4]),
        EQPreset(id: "night", nameKey: "preset.eq.night", gains: [-6, -4, -2, 0, 0, 1, 1, 0, -1, -2]),
    ]
    public static func id(for gains: [Float]) -> String? { all.first { $0.gains == gains }?.id }
}

// MARK: - Sidetone

public struct SidetoneSettings: Codable, Equatable {
    public var enabled = false
    public var gainDB: Float = -12
    /// false = direct (lowest latency, after input gain + high-pass); true = fully processed (to hear the chain).
    public var processed = false
    public init() {}
}

// MARK: - General

public struct GeneralSettings: Codable, Equatable {
    public var autoSwitchDefault = true     // become the default device when the adapter appears
    public var switchSystemSounds = true    // also route alert sounds
    public var lowLatency = true            // 128-frame IO buffers (sidetone); false = 512 (lower CPU)
    public var keepMicWarm = false          // run the mic path even when no app records (meters, faster start)
    public init() {}
}

// MARK: - Store

/// Persists all settings as JSON in UserDefaults.
public final class SettingsStore {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load<T: Codable>(_ key: String, _ fallback: T) -> T {
        guard let data = defaults.data(forKey: key), let v = try? JSONDecoder().decode(T.self, from: data) else { return fallback }
        return v
    }
    public func save<T: Codable>(_ key: String, _ value: T) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
