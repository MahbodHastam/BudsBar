import Testing
@testable import BudsProtocol

private func bytes(_ hex: String) -> [UInt8] {
    stride(from: 0, to: hex.count, by: 2).map { offset in
        let start = hex.index(hex.startIndex, offsetBy: offset)
        return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)!
    }
}

private func reply(_ command: UInt16, _ payload: [UInt8] = []) -> [UInt8] {
    SoundcoreFrame(command: command, payload: payload).encoded(header: SoundcoreFrame.replyHeader)
}

private func state(after data: [UInt8]) -> BudsState {
    var decoder = SoundcoreP40i().makeDecoder()
    var state = BudsState()
    _ = decoder.receive(data, updating: &state)
    return state
}

/// Firmware 01.61, both buds connected, noise cancelling with a scene.
private let bothBuds = bytes(
    "00010505000130312e363130312e363130303030303030303030303030303030302e312e38030800968c648c828c96967800"
    + "ffffffffffffffffffffff00ffffffffffffffffff00ffffffffffffffffff000000000000ffffffffffffffffff00ffffff"
    + "ffffffffffff0000000affff6366f4ff4444350051010201ff0100000000ffff016f0001015f0001020201ffffffffffffff"
    + "ffffff6789")
/// Firmware 01.72, only the right bud connected, normal mode.
private let rightBudOnly = bytes(
    "01000505ff00ffffffffff30312e373230303030303030303030303030303030302e312e3805000078787878787878787800"
    + "ffffffffffffffffffff05000000000000000000000000000000000000000000000000000000000000000000000000000000"
    + "0000000000000000000affff6366ffff4444330251000001ff0000000000ffff0031010100550001020101ffffffffffffff"
    + "ffffff")

@Test func soundcoreDecodesRecordedState() {
    let state = state(after: reply(0x0101, bothBuds))
    #expect(state.battery?.cells[.left] == .init(percent: 100, isCharging: false))
    #expect(state.battery?.cells[.right] == .init(percent: 100, isCharging: true))
    #expect(state.battery?.cells[.chargingCase] == .init(percent: 60, isCharging: false))
    #expect(state.noiseMode == .cancelling(.high))
    #expect(state.rawNoise == [0, 0x51, 1, 2, 1, 0xFF, 1])
    #expect(SoundcoreP40i().settings.allSatisfy(state.hasReported))
}

@Test func soundcoreLeavesOutAMissingBud() {
    let state = state(after: reply(0x0101, rightBudOnly))
    #expect(state.battery?.cells[.left] == nil)
    #expect(state.battery?.cells[.right] == .init(percent: 100, isCharging: false))
    #expect(state.noiseMode == .normal)
}

@Test func soundcoreDecodesNotifications() {
    let state = state(after: reply(0x0101, bothBuds) + reply(0x0103, [3, 4]) + reply(0x0104, [1, 0])
        + reply(0x0601, [1, 0x31, 0, 1, 0, 0, 0]))
    #expect(state.battery?.cells[.left] == .init(percent: 60, isCharging: true))
    #expect(state.battery?.cells[.right] == .init(percent: 80, isCharging: false))
    #expect(state.noiseMode == .transparency)
    #expect(state.noiseStrength == .adaptive)
}

@Test func soundcoreEncodesRequests() {
    let driver = SoundcoreP40i()
    #expect(driver.packet(for: .read(.battery), sequence: 1, state: BudsState())
        == Packet(bytes: bytes("08ee00000001010a0002"), replyID: 0x0101))
    // Nothing to write back until the buds have reported their settings.
    #expect(driver.packet(for: .write(.noiseMode(.normal)), sequence: 1, state: BudsState()) == nil)
    #expect(driver.packet(for: .write(.lowLag(true)), sequence: 1, state: state(after: reply(0x0101, bothBuds))) == nil)
}

@Test func soundcoreReachesEveryModeOneValueAtATime() throws {
    let driver = SoundcoreP40i()
    let modes: [NoiseMode] = [.normal, .transparency] + NoiseStrength.allCases.map(NoiseMode.cancelling)
    for start in [bothBuds, rightBudOnly] {
        for mode in modes {
            var state = state(after: reply(0x0101, start))
            for _ in 0..<driver.writesPerChange where !state.reflects(.noiseMode(mode)) {
                let old = try #require(state.rawNoise)
                let packet = try #require(driver.packet(for: .write(.noiseMode(mode)), sequence: 1, state: state))
                #expect(packet.replyID == 0x0681)
                let block = Array(packet.bytes[9..<16])
                #expect(zip(old, block).filter { $0 != $1 }.count == 1)
                // The buds only acknowledge the write. They do not have to report the new values.
                #expect(driver.acknowledge(packet, updating: &state))
                #expect(state.rawNoise == block)
            }
            #expect(state.reflects(.noiseMode(mode)), "\(mode)")
        }
    }
}

@Test func soundcoreAcknowledgesOnlyNoiseWrites() throws {
    let driver = SoundcoreP40i()
    let original = state(after: reply(0x0101, bothBuds))
    var state = original
    let read = try #require(driver.packet(for: .read(.noiseMode), sequence: 1, state: state))
    #expect(!driver.acknowledge(read, updating: &state))
    #expect(state == original)
}

@Test func soundcoreReassemblesSplitFramesAndSkipsCorruptOnes() {
    var decoder = SoundcoreFrameDecoder()
    let good = reply(0x0601, [2, 0x51, 0, 0, 0, 0, 0])
    var broken = good
    broken[broken.count - 1] ^= 1
    #expect(decoder.feed([0x00, 0x09, 0x12] + broken + good.prefix(8)).isEmpty)
    #expect(decoder.feed(Array(good.dropFirst(8))).map(\.command) == [0x0601])
}

@Test func soundcoreIgnoresMalformedPayloads() {
    var data: [UInt8] = []
    for command: UInt16 in [0x0101, 0x0103, 0x0104, 0x0601] { data += reply(command) + reply(command, [9]) }
    data += reply(0x0601, [7, 0x51, 0, 0, 0, 0, 0])
    #expect(state(after: data) == BudsState())
}
