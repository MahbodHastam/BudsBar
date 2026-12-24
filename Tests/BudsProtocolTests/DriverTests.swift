import Testing
@testable import BudsProtocol

/// Rules that every driver has to follow.
@Test(arguments: Drivers.all.map(\.name)) func driverIsConsistent(name: String) throws {
    let driver = try #require(Drivers.named(name))
    #expect(Drivers.all.filter { $0.name == name }.count == 1)
    #expect(Drivers.matching(bluetoothName: name)?.name == name)
    #expect(driver.serviceUUID.count == 16)
    for setting in driver.settings {
        #expect(driver.packet(for: .read(setting), sequence: 1, state: BudsState()) != nil, "\(setting) cannot be read")
    }
    for change in driver.soundProfiles.values.joined() + driver.flatSound {
        #expect(driver.settings.contains(change.setting))
        #expect(driver.packet(for: .write(change), sequence: 1, state: BudsState()) != nil, "\(change) cannot be written")
    }
    var decoder = driver.makeDecoder()
    var state = BudsState()
    #expect(decoder.receive([], updating: &state).isEmpty)
    #expect(state == BudsState())
}

private struct NamedDriver: BudsDriver {
    var name: String
    let serviceUUID: [UInt8] = []
    let settings: Set<Setting> = []
    let soundProfiles: [SoundProfile: [Change]] = [:]
    let flatSound: [Change] = []

    func packet(for request: Request, sequence: UInt8, state: BudsState) -> Packet? { nil }
    func makeDecoder() -> any ReplyDecoder { CMFBuds2Plus().makeDecoder() }
}

@Test func matchesTheMostSpecificName() {
    let drivers = [NamedDriver(name: "Buds 2"), NamedDriver(name: "Buds 2 Plus")]
    for list in [drivers, drivers.reversed()] {
        #expect(Drivers.matching(bluetoothName: "My Buds 2 Plus", in: list)?.name == "Buds 2 Plus")
        #expect(Drivers.matching(bluetoothName: "BUDS 2 plus", in: list)?.name == "Buds 2 Plus")
        #expect(Drivers.matching(bluetoothName: "Buds 2", in: list)?.name == "Buds 2")
        #expect(Drivers.matching(bluetoothName: "Headphones", in: list) == nil)
        #expect(Drivers.matching(bluetoothName: nil, in: list) == nil)
    }
}
