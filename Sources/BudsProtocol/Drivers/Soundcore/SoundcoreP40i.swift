/// Soundcore P40i (model A3955). Experimental: written from the protocol that OpenSCQ30 documents
/// (https://github.com/Oppzippy/OpenSCQ30) and tested with recorded replies only, not with real buds.
///
/// Left out on purpose: the equalizer, because writing it also rewrites the owner's HearID hearing
/// profile, and the gaming and movie modes, because no known message reads them back.
public struct SoundcoreP40i: BudsDriver {
    static let readState: UInt16 = 0x0101
    static let writeNoise: UInt16 = 0x0681

    public let name = "Soundcore P40i"
    public let isExperimental = true
    public let serviceUUID: [UInt8] = [
        0x0C, 0xF1, 0x2D, 0x31, 0xFA, 0xC3, 0x45, 0x53, 0xBD, 0x80, 0xD6, 0x83, 0x2E, 0x7B, 0x39, 0x55,
    ]
    public let settings: Set<Setting> = [.battery, .noiseMode]
    public let soundProfiles: [SoundProfile: [Change]] = [:]
    public let flatSound: [Change] = []
    /// Noise cancelling on, then its kind, then its level.
    public let writesPerChange = 3

    public init() {}

    public func packet(for request: Request, sequence: UInt8, state: BudsState) -> Packet? {
        switch request {
        case .read(let setting):
            // One reply holds every setting.
            guard settings.contains(setting) else { return nil }
            return Packet(bytes: SoundcoreFrame(command: Self.readState).encoded, replyID: Self.readState)
        case .write(.noiseMode(let mode)):
            guard let noise = state.rawNoise.flatMap(SoundcoreNoise.init) else { return nil }
            let frame = SoundcoreFrame(command: Self.writeNoise, payload: noise.step(toward: mode).bytes)
            return Packet(bytes: frame.encoded, replyID: Self.writeNoise)
        case .write:
            return nil
        }
    }

    /// Right after a noise change, the buds can still report the old mode when asked.
    public func acknowledge(_ packet: Packet, updating state: inout BudsState) -> Bool {
        guard packet.replyID == Self.writeNoise,
              let noise = SoundcoreNoise(Array(packet.bytes.dropFirst(SoundcoreFrame.prefixLength).dropLast())) else { return false }
        state.apply(noise)
        return true
    }

    public func makeDecoder() -> any ReplyDecoder { SoundcoreP40iDecoder() }
}

struct SoundcoreP40iDecoder: ReplyDecoder {
    private var frames = SoundcoreFrameDecoder()

    mutating func receive(_ bytes: [UInt8], updating state: inout BudsState) -> [UInt16] {
        frames.feed(bytes).map { frame in
            state.apply(frame)
            return frame.command
        }
    }
}

private extension BudsState {
    /// Folds in a reply or a notification. Unknown and malformed frames are ignored.
    mutating func apply(_ frame: SoundcoreFrame) {
        let data = frame.payload
        switch frame.command {
        case SoundcoreP40i.readState:
            // Role and link (2), battery (4), firmware (10), serial number (16), unknown (5), case battery,
            // equalizer (22), HearID (49), unknown (1), touch controls (9), noise (7), then other settings.
            guard data.count >= 126 else { return }
            var cells: [Battery.Part: Battery.Cell] = [:]
            // A bud that is not connected reports 255 as its charging state.
            if data[4] <= 1 { cells[.left] = .init(level: data[2], isCharging: data[4] == 1) }
            if data[5] <= 1 { cells[.right] = .init(level: data[3], isCharging: data[5] == 1) }
            cells[.chargingCase] = .init(level: data[37], isCharging: false)
            battery = Battery(cells: cells)
            applyNoise(Array(data[119..<126]))
        case 0x0103:
            guard data.count >= 2 else { return }
            for (part, level) in zip([Battery.Part.left, .right], data) {
                guard let old = battery?.cells[part], let cell = Battery.Cell(level: level, isCharging: old.isCharging) else { continue }
                battery?.cells[part] = cell
            }
        case 0x0104:
            guard data.count >= 2 else { return }
            for (part, value) in zip([Battery.Part.left, .right], data) where value <= 1 {
                battery?.cells[part]?.isCharging = value == 1
            }
        case 0x0601:
            applyNoise(data)
        default:
            break
        }
    }

    private mutating func applyNoise(_ data: [UInt8]) {
        if let noise = SoundcoreNoise(data) { apply(noise) }
    }

    mutating func apply(_ noise: SoundcoreNoise) {
        rawNoise = noise.bytes
        noiseMode = noise.mode
        noiseStrength = noise.strength
    }
}

private extension Battery.Cell {
    /// The buds report their battery in five steps.
    init?(level: UInt8, isCharging: Bool) {
        guard level <= 5 else { return nil }
        self.init(percent: Int(level) * 20, isCharging: isCharging)
    }
}

/// The noise settings, which the buds only accept all at once:
/// `mode | manual level, adaptive level | transparency kind | cancelling kind | wind | sensitivity | scene`
struct SoundcoreNoise: Equatable {
    private(set) var bytes: [UInt8]

    private static let cancelling: UInt8 = 0
    private static let transparency: UInt8 = 1
    private static let normal: UInt8 = 2
    private static let manualKind: UInt8 = 0
    private static let adaptiveKind: UInt8 = 1

    /// Nil when a value is out of range, because writing back a misread block could change other settings.
    init?(_ bytes: [UInt8]) {
        guard bytes.count == 7, bytes[0] <= 2, bytes[2] <= 1, bytes[3] <= 2 else { return nil }
        self.bytes = bytes
    }

    private var manualLevel: UInt8 { bytes[1] >> 4 }

    var mode: NoiseMode {
        switch bytes[0] {
        case Self.normal: .normal
        case Self.transparency: .transparency
        default: .cancelling(strength)
        }
    }

    /// The buds have five manual levels and the panel has three. Scenes chosen in the Soundcore app
    /// have no match in the panel, so they show the manual level, which is not in use then.
    var strength: NoiseStrength {
        if bytes[3] == Self.adaptiveKind { return .adaptive }
        return switch manualLevel {
        case ...2: .low
        case 3: .mid
        default: .high
        }
    }

    /// The next settings on the way to a mode. The buds can reject a message that changes several values, or one
    /// that is not in use, so change one at a time, as the Soundcore app does.
    func step(toward mode: NoiseMode) -> SoundcoreNoise {
        var next = self
        switch mode {
        case .normal: next.bytes[0] = Self.normal
        case .transparency: next.bytes[0] = Self.transparency
        case .cancelling(let target):
            let kind = target == .adaptive ? Self.adaptiveKind : Self.manualKind
            if bytes[0] != Self.cancelling {
                next.bytes[0] = Self.cancelling
            } else if bytes[3] != kind {
                next.bytes[3] = kind
            } else if strength != target {
                let level: UInt8 = switch target {
                case .low: 1
                case .mid: 3
                case .high, .adaptive: 5
                }
                next.bytes[1] = level << 4 | bytes[1] & 0x0F
            }
        }
        return next
    }
}
