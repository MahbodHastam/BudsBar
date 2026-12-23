public enum NoiseStrength: UInt8, CaseIterable, Sendable {
    case low = 3, mid = 2, high = 1, adaptive = 4
}

public enum NoiseMode: Equatable, Sendable {
    case normal
    case transparency
    case cancelling(NoiseStrength)

    init?(raw: UInt8) {
        switch raw {
        case 5: self = .normal
        case 7: self = .transparency
        default:
            guard let strength = NoiseStrength(rawValue: raw) else { return nil }
            self = .cancelling(strength)
        }
    }

    var raw: UInt8 {
        switch self {
        case .normal: 5
        case .transparency: 7
        case .cancelling(let strength): strength.rawValue
        }
    }
}

public struct UltraBass: Equatable, Sendable {
    public static let levels = 1...5

    public var isOn: Bool
    /// The buds store twice the level that Nothing X shows. The raw value is kept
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

    /// Band count and total gain, then (kind, gain, frequency, Q) for each band.
    private static let payloadLength = 5 + 3 * 13

    init?(_ data: [UInt8]) {
        guard data.count >= Self.payloadLength, data[0] == 3 else { return nil }
        var gains: [UInt8: Float] = [:]
        for start in stride(from: 5, to: Self.payloadLength, by: 13) {
            let bits = (0..<4).reduce(UInt32(0)) { $0 | UInt32(data[start + 1 + $1]) << (8 * $1) }
            gains[data[start]] = Float(bitPattern: bits)
        }
        guard let bass = gains[0], let mid = gains[1], let treble = gains[2],
              [bass, mid, treble].allSatisfy(Self.range.contains) else { return nil }
        self.init(bass: bass, mid: mid, treble: treble)
    }

    var payload: [UInt8] {
        func bytes(_ value: Float) -> [UInt8] {
            (0..<4).map { UInt8(truncatingIfNeeded: value.bitPattern >> (8 * $0)) }
        }
        // Lowering the total by the largest boost keeps loud passages from clipping.
        var data: [UInt8] = [3] + bytes(-max(bass, mid, treble, 0))
        // Frequencies and Q values as CMF Buds 2 Plus report them.
        for (kind, gain, frequency, q) in [(1, mid, 980, 0.66), (2, treble, 3500, 1), (0, bass, 140, 0.8)]
            as [(UInt8, Float, Float, Float)] {
            data += [kind] + bytes(gain) + bytes(frequency) + bytes(q)
        }
        return data + [UInt8](repeating: 0, count: 9)
    }
}

/// The equalizer as the buds hold it: the selected preset and the stored custom curve.
public struct Equalizer: Equatable, Sendable {
    /// No preset and no boost.
    public static let flat = Equalizer(preset: SoundProfile.customPreset, curve: EqualizerCurve())

    public var preset: UInt8
    public var curve: EqualizerCurve

    public init(preset: UInt8, curve: EqualizerCurve) {
        self.preset = preset
        self.curve = curve
    }

    public var changes: [Change] { [.equalizerCurve(curve), .equalizerPreset(preset)] }
}

/// The three sound choices in the panel. The buds have no bass or treble preset,
/// so those two use the custom curve.
public enum SoundProfile: CaseIterable, Sendable {
    case standard, bass, treble

    static let defaultPreset: UInt8 = 0
    static let customPreset: UInt8 = 6

    var curve: EqualizerCurve? {
        switch self {
        case .standard: nil
        case .bass: EqualizerCurve(bass: 4)
        case .treble: EqualizerCurve(treble: 4)
        }
    }

    public var changes: [Change] {
        guard let curve else { return [.equalizerPreset(Self.defaultPreset)] }
        return [.equalizerCurve(curve), .equalizerPreset(Self.customPreset)]
    }
}

public struct Battery: Equatable, Sendable {
    public enum Part: UInt8, CaseIterable, Sendable {
        case left = 2, right = 3, chargingCase = 4
    }

    public struct Cell: Equatable, Sendable {
        public var percent: Int
        public var isCharging: Bool
    }

    public var cells: [Part: Cell]
}

/// A setting that can be read from the buds.
public enum Query: UInt16, CaseIterable, Sendable {
    case battery = 0xC007
    case noiseMode = 0xC01E
    case ultraBass = 0xC04E
    case lowLag = 0xC041
    case spatialAudio = 0xC04F
    case inEarDetection = 0xC00E
    case equalizerPreset = 0xC050
    case equalizerCurve = 0xC044

    public var frame: Frame { Frame(command: rawValue) }
}

/// A change to a setting, with the query that reads it back.
public enum Change: Equatable, Sendable {
    case noiseMode(NoiseMode)
    case ultraBass(UltraBass)
    case lowLag(Bool)
    case spatialAudio(Bool)
    case inEarDetection(Bool)
    case equalizerPreset(UInt8)
    case equalizerCurve(EqualizerCurve)

    public var frame: Frame {
        switch self {
        case .noiseMode(let mode): Frame(command: 0xF00F, payload: [1, mode.raw, 0])
        case .ultraBass(let bass): Frame(command: 0xF051, payload: [bass.isOn ? 1 : 0, bass.rawLevel])
        case .lowLag(let isOn): Frame(command: 0xF040, payload: [isOn ? 1 : 2, 0])
        case .spatialAudio(let isOn): Frame(command: 0xF052, payload: [isOn ? 1 : 0, 0])
        case .inEarDetection(let isOn): Frame(command: 0xF004, payload: [1, 1, isOn ? 1 : 0])
        case .equalizerPreset(let preset): Frame(command: 0xF01D, payload: [preset, 0])
        case .equalizerCurve(let curve): Frame(command: 0xF041, payload: curve.payload)
        }
    }

    public var readback: Query {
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

    /// Nil when the buds use another preset or curve, for example one chosen in Nothing X.
    public var soundProfile: SoundProfile? {
        switch equalizerPreset {
        case SoundProfile.defaultPreset: .standard
        case SoundProfile.customPreset: SoundProfile.allCases.first { $0.curve != nil && $0.curve == equalizerCurve }
        default: nil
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

    /// Folds in a reply or a notification. Unknown and malformed frames are ignored.
    public mutating func apply(_ frame: Frame) {
        let data = frame.payload
        switch frame.command {
        case 0x4007, 0xE001:
            if let battery = Battery(data) { self.battery = battery }
        case 0x401E, 0xE003:
            // (kind, value, 0) triples: kind 1 is the mode, kind 2 the last strength.
            for index in stride(from: 0, to: data.count - 1, by: 3) {
                if data[index] == 1, let mode = NoiseMode(raw: data[index + 1]) { noiseMode = mode }
                if data[index] == 2, let strength = NoiseStrength(rawValue: data[index + 1]) { noiseStrength = strength }
            }
        case 0x404E:
            if data.count >= 2 { ultraBass = UltraBass(isOn: data[0] == 1, rawLevel: data[1]) }
        case 0x4041:
            if let value = data.first, value == 1 || value == 2 { lowLag = value == 1 }
        case 0x404F:
            if let value = data.first { spatialAudio = value != 0 }
        case 0x400E:
            // A count, then (feature, value) pairs. Feature 1 is in-ear detection.
            for index in stride(from: 1, to: data.count - 1, by: 2) where data[index] == 1 {
                inEarDetection = data[index + 1] == 1
            }
        case 0x4050:
            if let preset = data.first { equalizerPreset = preset }
        case 0x4044:
            if let curve = EqualizerCurve(data) { equalizerCurve = curve }
        default:
            break
        }
    }
}

private extension Battery {
    /// `count`, then a (part, level) pair for each cell. Bit 7 of the level means charging.
    init?(_ data: [UInt8]) {
        guard let count = data.first, data.count >= 1 + Int(count) * 2 else { return nil }
        cells = [:]
        for index in 0..<Int(count) {
            let level = data[2 + index * 2]
            guard let part = Part(rawValue: data[1 + index * 2]), level & 0x7F <= 100 else { continue }
            cells[part] = Cell(percent: Int(level & 0x7F), isCharging: level & 0x80 != 0)
        }
    }
}
