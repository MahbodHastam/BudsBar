/// Everything the app needs to know about one earbud model. To support a new model, add a type
/// that conforms to this under `Drivers/` and list it in `Drivers.all`.
public protocol BudsDriver: Sendable {
    /// Shown in the panel, and saved to recognize the buds after they are renamed, so do not change
    /// it later. Buds match when their Bluetooth name contains it, in upper or lower case.
    var name: String { get }
    /// True until someone has run the self-test on real buds. The panel then says so.
    var isExperimental: Bool { get }
    /// The 16 bytes of the RFCOMM service that carries the settings.
    var serviceUUID: [UInt8] { get }
    /// The settings that the buds report. The panel shows controls for these only.
    var settings: Set<Setting> { get }
    /// The changes that select each sound profile. Leave out the profiles the buds cannot play.
    var soundProfiles: [SoundProfile: [Change]] { get }
    /// The changes that clear a sound profile when there is no earlier equalizer to restore.
    var flatSound: [Change] { get }
    /// The most writes that one change can take. After each one the app reads the setting back, unless
    /// `acknowledge` handled the reply, and asks for the next packet until the state has the change.
    var writesPerChange: Int { get }

    /// The bytes for a request, or nil when the buds do not support it. `sequence` counts from 1 to
    /// 250 and starts again; protocols without sequence numbers can ignore it.
    /// `state` is what the buds last reported, for protocols that write several settings at once.
    func packet(for request: Request, sequence: UInt8, state: BudsState) -> Packet?
    /// For buds that reply to a write before their own reports have the new value, so reading it back
    /// would return the old one. Stores what `packet` wrote in `state` and returns true. The default
    /// returns false, and the app reads the setting back.
    func acknowledge(_ packet: Packet, updating state: inout BudsState) -> Bool
    /// Called for every new connection.
    func makeDecoder() -> any ReplyDecoder
}

public enum Request: Equatable, Sendable {
    case read(Setting)
    case write(Change)
}

public struct Packet: Equatable, Sendable {
    public var bytes: [UInt8]
    /// Identifies the reply to this packet. Reads with the same ID are sent only once at a time,
    /// so settings that arrive together in one reply should share it.
    public var replyID: UInt16

    public init(bytes: [UInt8], replyID: UInt16) {
        self.bytes = bytes
        self.replyID = replyID
    }
}

/// Turns received data into settings. Data can arrive split or merged, so keep incomplete messages.
public protocol ReplyDecoder {
    /// Stores what the buds report in `state` and returns the reply IDs of the messages received.
    /// Ignore unknown and malformed messages.
    mutating func receive(_ bytes: [UInt8], updating state: inout BudsState) -> [UInt16]
}

extension BudsDriver {
    public var isExperimental: Bool { false }
    public var writesPerChange: Int { 1 }
    public func acknowledge(_ packet: Packet, updating state: inout BudsState) -> Bool { false }

    /// Nil when the buds use another preset or curve, for example one chosen in the maker's app.
    public func soundProfile(in state: BudsState) -> SoundProfile? {
        SoundProfile.allCases.first { soundProfiles[$0]?.allSatisfy(state.reflects) == true }
    }
}

public enum Drivers {
    public static let all: [any BudsDriver] = [CMFBuds2Plus(), SoundcoreP40i()]

    /// The longest matching name wins, so "Buds 2" does not claim "Buds 2 Plus".
    public static func matching(bluetoothName: String?, in drivers: [any BudsDriver] = all) -> (any BudsDriver)? {
        guard let bluetoothName = bluetoothName?.lowercased() else { return nil }
        return drivers.filter { bluetoothName.contains($0.name.lowercased()) }.max { $0.name.count < $1.name.count }
    }

    public static func named(_ name: String?) -> (any BudsDriver)? {
        all.first { $0.name == name }
    }
}
