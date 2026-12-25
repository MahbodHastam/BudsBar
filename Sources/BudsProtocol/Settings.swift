// The settings that the panel can show, independent of how any earbuds encode them.

public enum NoiseStrength: CaseIterable, Sendable {
    case low, mid, high, adaptive
}

public enum NoiseMode: Equatable, Sendable {
    case normal
    case transparency
    case cancelling(NoiseStrength)
}

public struct UltraBass: Equatable, Sendable {
    public static let levels = 1...5

    public var isOn: Bool
    /// Twice the level that is shown, which is how CMF buds store it. The raw value is kept
    /// so switching bass off does not change the stored strength.
    public var rawLevel: UInt8

    public init(isOn: Bool, rawLevel: UInt8) {
        self.isOn = isOn
        self.rawLevel = rawLevel
    }

    public init(level: Int) {
        self.init(isOn: true, rawLevel: UInt8(min(max(level, 1), 5) * 2))
    }

    public var level: Int { min(max(Int(rawLevel) / 2, 1), 5) }
}

/// The custom three-band equalizer curve, in dB.
public struct EqualizerCurve: Equatable, Sendable {
    public static let range: ClosedRange<Float> = -6...6

    public var bass: Float
    public var mid: Float
    public var treble: Float

    public init(bass: Float = 0, mid: Float = 0, treble: Float = 0) {
        self.bass = bass
        self.mid = mid
        self.treble = treble
    }
}

/// The equalizer as the buds hold it: the selected preset and the stored custom curve.
/// Preset numbers belong to the model.
public struct Equalizer: Equatable, Sendable {
    public var preset: UInt8
    public var curve: EqualizerCurve

    public init(preset: UInt8, curve: EqualizerCurve) {
        self.preset = preset
        self.curve = curve
    }

    public var changes: [Change] { [.equalizerCurve(curve), .equalizerPreset(preset)] }
}

/// The sound choices in the panel. Each driver decides how its buds play them.
public enum SoundProfile: CaseIterable, Sendable {
    case standard, bass, treble
}

public struct Battery: Equatable, Sendable {
    public enum Part: CaseIterable, Sendable {
        case left, right, chargingCase
    }

    public struct Cell: Equatable, Sendable {
        public var percent: Int
        public var isCharging: Bool

        public init(percent: Int, isCharging: Bool) {
            self.percent = percent
            self.isCharging = isCharging
        }
    }

    public var cells: [Part: Cell]

    public init(cells: [Part: Cell]) {
        self.cells = cells
    }
}

/// Something that can be read from the buds, in the order the app asks for it.
public enum Setting: CaseIterable, Sendable {
    case battery, noiseMode, ultraBass, lowLag, spatialAudio, inEarDetection, equalizerPreset, equalizerCurve
}

public enum Change: Equatable, Sendable {
    case noiseMode(NoiseMode)
    case ultraBass(UltraBass)
    case lowLag(Bool)
    case spatialAudio(Bool)
    case inEarDetection(Bool)
    case equalizerPreset(UInt8)
    case equalizerCurve(EqualizerCurve)

    /// The setting that this changes.
    public var setting: Setting {
        switch self {
        case .noiseMode: .noiseMode
        case .ultraBass: .ultraBass
        case .lowLag: .lowLag
        case .spatialAudio: .spatialAudio
        case .inEarDetection: .inEarDetection
        case .equalizerPreset: .equalizerPreset
        case .equalizerCurve: .equalizerCurve
        }
    }
}

/// What the buds have reported. A nil value has not been reported yet.
public struct BudsState: Equatable, Sendable {
    public var battery: Battery?
    public var noiseMode: NoiseMode?
    /// The strength the buds last used for noise cancelling, reported in every mode.
    public var noiseStrength: NoiseStrength?
    /// The noise settings as the buds sent them, for drivers that have to write them back together.
    public var rawNoise: [UInt8]?
    public var ultraBass: UltraBass?
    public var lowLag: Bool?
    public var spatialAudio: Bool?
    public var inEarDetection: Bool?
    public var equalizerPreset: UInt8?
    public var equalizerCurve: EqualizerCurve?

    public init() {}

    public var equalizer: Equalizer? {
        guard let equalizerPreset, let equalizerCurve else { return nil }
        return Equalizer(preset: equalizerPreset, curve: equalizerCurve)
    }

    public func hasReported(_ setting: Setting) -> Bool {
        switch setting {
        case .battery: battery != nil
        case .noiseMode: noiseMode != nil
        case .ultraBass: ultraBass != nil
        case .lowLag: lowLag != nil
        case .spatialAudio: spatialAudio != nil
        case .inEarDetection: inEarDetection != nil
        case .equalizerPreset: equalizerPreset != nil
        case .equalizerCurve: equalizerCurve != nil
        }
    }

    /// Whether the buds have reported the value that a change asks for.
    public func reflects(_ change: Change) -> Bool {
        switch change {
        case .noiseMode(let mode): noiseMode == mode
        case .ultraBass(let bass): ultraBass == bass
        case .lowLag(let isOn): lowLag == isOn
        case .spatialAudio(let isOn): spatialAudio == isOn
        case .inEarDetection(let isOn): inEarDetection == isOn
        case .equalizerPreset(let preset): equalizerPreset == preset
        case .equalizerCurve(let curve): equalizerCurve == curve
        }
    }
}
