/// CMF Buds 2 Plus, checked with firmware 1.0.1.54.
public struct CMFBuds2Plus: BudsDriver {
    static let defaultPreset: UInt8 = 0
    static let customPreset: UInt8 = 6

    public let name = "CMF Buds 2 Plus"
    public let serviceUUID: [UInt8] = [
        0xAE, 0xAC, 0x4A, 0x03, 0xDF, 0xF5, 0x49, 0x8F, 0x84, 0x3A, 0x34, 0x48, 0x7C, 0xF1, 0x33, 0xEB,
    ]
    public let settings = Set(Setting.allCases)
    /// The buds have no bass or treble preset, so those two use the custom curve.
    public let soundProfiles: [SoundProfile: [Change]] = [
        .standard: [.equalizerPreset(defaultPreset)],
        .bass: Equalizer(preset: customPreset, curve: EqualizerCurve(bass: 4)).changes,
        .treble: Equalizer(preset: customPreset, curve: EqualizerCurve(treble: 4)).changes,
    ]
    public let flatSound = Equalizer(preset: customPreset, curve: EqualizerCurve()).changes

    public init() {}

    public func packet(for request: Request, sequence: UInt8, state: BudsState) -> Packet? {
        var frame = switch request {
        case .read(let setting): Self.frame(reading: setting)
        case .write(let change): Self.frame(writing: change)
        }
        frame.operation = sequence
        // A reply repeats the request's command with the top bit cleared.
        return Packet(bytes: frame.encoded, replyID: frame.command & 0x7FFF)
    }

    public func makeDecoder() -> any ReplyDecoder { CMFReplyDecoder() }

    static func frame(reading setting: Setting) -> CMFFrame {
        let command: UInt16 = switch setting {
        case .battery: 0xC007
        case .noiseMode: 0xC01E
        case .ultraBass: 0xC04E
        case .lowLag: 0xC041
        case .spatialAudio: 0xC04F
        case .inEarDetection: 0xC00E
        case .equalizerPreset: 0xC050
        case .equalizerCurve: 0xC044
        }
        return CMFFrame(command: command)
    }

    static func frame(writing change: Change) -> CMFFrame {
        switch change {
        case .noiseMode(let mode): CMFFrame(command: 0xF00F, payload: [1, mode.raw, 0])
        case .ultraBass(let bass): CMFFrame(command: 0xF051, payload: [bass.isOn ? 1 : 0, bass.rawLevel])
        case .lowLag(let isOn): CMFFrame(command: 0xF040, payload: [isOn ? 1 : 2, 0])
        case .spatialAudio(let isOn): CMFFrame(command: 0xF052, payload: [isOn ? 1 : 0, 0])
        case .inEarDetection(let isOn): CMFFrame(command: 0xF004, payload: [1, 1, isOn ? 1 : 0])
        case .equalizerPreset(let preset): CMFFrame(command: 0xF01D, payload: [preset, 0])
        case .equalizerCurve(let curve): CMFFrame(command: 0xF041, payload: curve.payload)
        }
    }
}

struct CMFReplyDecoder: ReplyDecoder {
    private var frames = CMFFrameDecoder()

    mutating func receive(_ bytes: [UInt8], updating state: inout BudsState) -> [UInt16] {
        frames.feed(bytes).map { frame in
            state.apply(frame)
            return frame.command
        }
    }
}

extension BudsState {
    /// Folds in a reply or a notification. Unknown and malformed frames are ignored.
    mutating func apply(_ frame: CMFFrame) {
        let data = frame.payload
        switch frame.command {
        case 0x4007, 0xE001:
            if let battery = Battery(data) { self.battery = battery }
        case 0x401E, 0xE003:
            // (kind, value, 0) triples: kind 1 is the mode, kind 2 the last strength.
            for index in stride(from: 0, to: data.count - 1, by: 3) {
                if data[index] == 1, let mode = NoiseMode(raw: data[index + 1]) { noiseMode = mode }
                if data[index] == 2, let strength = NoiseStrength(raw: data[index + 1]) { noiseStrength = strength }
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

// MARK: - Values

private extension NoiseStrength {
    init?(raw: UInt8) {
        guard let strength = Self.allCases.first(where: { $0.raw == raw }) else { return nil }
        self = strength
    }

    var raw: UInt8 {
        switch self {
        case .high: 1
        case .mid: 2
        case .low: 3
        case .adaptive: 4
        }
    }
}

private extension NoiseMode {
    init?(raw: UInt8) {
        switch raw {
        case 5: self = .normal
        case 7: self = .transparency
        default:
            guard let strength = NoiseStrength(raw: raw) else { return nil }
            self = .cancelling(strength)
        }
    }

    var raw: UInt8 {
        switch self {
        case .normal: 5
        case .transparency: 7
        case .cancelling(let strength): strength.raw
        }
    }
}

extension EqualizerCurve {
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
        // Frequencies and Q values as the buds report them.
        for (kind, gain, frequency, q) in [(1, mid, 980, 0.66), (2, treble, 3500, 1), (0, bass, 140, 0.8)]
            as [(UInt8, Float, Float, Float)] {
            data += [kind] + bytes(gain) + bytes(frequency) + bytes(q)
        }
        return data + [UInt8](repeating: 0, count: 9)
    }
}

private extension Battery {
    /// `count`, then a (part, level) pair for each cell. Bit 7 of the level means charging.
    init?(_ data: [UInt8]) {
        guard let count = data.first, data.count >= 1 + Int(count) * 2 else { return nil }
        let parts: [UInt8: Part] = [2: .left, 3: .right, 4: .chargingCase]
        self.init(cells: [:])
        for index in 0..<Int(count) {
            let level = data[2 + index * 2]
            guard let part = parts[data[1 + index * 2]], level & 0x7F <= 100 else { continue }
            cells[part] = Cell(percent: Int(level & 0x7F), isCharging: level & 0x80 != 0)
        }
    }
}
