import Testing
@testable import BudsProtocol

private func bytes(_ hex: String) -> [UInt8] {
    stride(from: 0, to: hex.count, by: 2).map { offset in
        let start = hex.index(hex.startIndex, offsetBy: offset)
        return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)!
    }
}

// Captured from CMF Buds 2 Plus, firmware 1.0.1.54.
private let batteryReply = bytes("556001074005000102026403643289")
private let noiseReply = bytes("5560011e40060002010500020100852a")
private let bassReply = bytes("5560014e400200030008225a")
private let lowLagReply = bytes("5560014140010004025368")

@Test func decodesCapturedReplies() {
    var decoder = FrameDecoder()
    var state = BudsState()
    let frames = decoder.feed(batteryReply + noiseReply + bassReply + lowLagReply)
    frames.forEach { state.apply($0) }

    #expect(frames.count == 4)
    #expect(state.battery?.cells[.left] == .init(percent: 100, isCharging: false))
    #expect(state.battery?.cells[.right] == .init(percent: 100, isCharging: false))
    #expect(state.battery?.cells[.chargingCase] == nil)
    #expect(state.noiseMode == .normal)
    #expect(state.noiseStrength == .high)
    #expect(state.ultraBass == UltraBass(isOn: false, rawLevel: 8))
    #expect(state.lowLag == false)
}

private let presetReply = bytes("55600150400100010392b9")
private let curveReply = bytes("55600144402c00030300000000010000000000007544c3f5283f020000000000c05a450000803f000000000000000c43cdcc4c3fe813")

@Test func decodesCapturedEqualizer() {
    var decoder = FrameDecoder()
    var state = BudsState()
    decoder.feed(presetReply + curveReply).forEach { state.apply($0) }
    #expect(state.equalizerPreset == 3)
    #expect(state.equalizerCurve == EqualizerCurve())
    #expect(state.soundProfile == nil)
    // A flat curve encodes to exactly what the buds report, plus padding.
    #expect(Array(EqualizerCurve().payload.dropFirst(5).dropLast(9)) == Array(curveReply[13..<52]))
}

@Test func decodesCapturedToggles() {
    var decoder = FrameDecoder()
    var state = BudsState()
    decoder.feed(bytes("5560010e4003000101010089d0") + bytes("5560014f400100020111e7")).forEach { state.apply($0) }
    #expect(state.inEarDetection == false)
    #expect(state.spatialAudio == true)
    #expect(Change.inEarDetection(true).frame.payload == [1, 1, 1])
    #expect(Change.spatialAudio(false).frame.payload == [0, 0])
}

@Test func decodesCapturedNotifications() {
    var decoder = FrameDecoder()
    var state = BudsState()
    let pushed = bytes("5520014140010000025598") + bytes("5520014f400100000114b7")
        + bytes("55200103e00600000105000204003294") + bytes("5520014e400200000004e39c")
    let frames = decoder.feed(pushed)
    frames.forEach { state.apply($0) }
    #expect(frames.count == 4)
    #expect(state.reflects(.lowLag(false)))
    #expect(state.reflects(.spatialAudio(true)))
    #expect(state.reflects(.noiseMode(.normal)))
    #expect(state.noiseStrength == .adaptive)
    #expect(state.reflects(.ultraBass(UltraBass(isOn: false, rawLevel: 4))))
    #expect(!state.reflects(.lowLag(true)))
    #expect(!state.reflects(.inEarDetection(false)))
}

@Test func soundProfilesRoundTrip() {
    for mode in SoundProfile.allCases {
        var state = BudsState()
        for change in mode.changes {
            let command: UInt16 = change.readback.rawValue & 0x7FFF
            state.apply(Frame(command: command, payload: change.frame.payload))
        }
        #expect(state.soundProfile == mode)
    }
}

@Test func equalizerRoundTripsWithoutSelectingAProfile() {
    for equalizer in [Equalizer.flat, Equalizer(preset: 3, curve: EqualizerCurve(bass: 2, mid: -1.5, treble: 6))] {
        var state = BudsState()
        for change in equalizer.changes {
            state.apply(Frame(command: change.readback.rawValue & 0x7FFF, payload: change.frame.payload))
        }
        #expect(state.equalizer == equalizer)
        #expect(state.soundProfile == nil)
    }
}

@Test func reassemblesSplitFramesAndSkipsNoise() {
    var decoder = FrameDecoder()
    #expect(decoder.feed([0x00, 0x55, 0x12] + noiseReply.prefix(6)).isEmpty)
    #expect(decoder.feed(Array(noiseReply.dropFirst(6))).count == 1)
}

@Test func dropsCorruptFrameButKeepsNext() {
    var broken = batteryReply
    broken[broken.count - 1] ^= 1
    var decoder = FrameDecoder()
    #expect(decoder.feed(broken + noiseReply).map(\.command) == [0x401E])
}

@Test func encodedFramesDecode() {
    var decoder = FrameDecoder()
    let frame = Frame(command: 0xC007, operation: 9, payload: [1, 2])
    #expect(decoder.feed(frame.encoded) == [frame])
}

@Test func encodesChanges() {
    #expect(Change.noiseMode(.normal).frame.payload == [1, 5, 0])
    #expect(Change.noiseMode(.transparency).frame.payload == [1, 7, 0])
    #expect(Change.noiseMode(.cancelling(.adaptive)).frame.payload == [1, 4, 0])
    #expect(Change.ultraBass(UltraBass(level: 5)).frame.payload == [1, 10])
    #expect(Change.ultraBass(UltraBass(isOn: false, rawLevel: 3)).frame.payload == [0, 3])
    #expect(Change.lowLag(true).frame.payload == [1, 0])
    #expect(Change.lowLag(false).frame.payload == [2, 0])
}

@Test func ignoresMalformedPayloads() {
    var state = BudsState()
    for command: UInt16 in [0x4007, 0x401E, 0x404E, 0x4041, 0x4050, 0x4044, 0x404F, 0x400E] {
        state.apply(Frame(command: command))
    }
    state.apply(Frame(command: 0x4007, payload: [9, 2]))
    state.apply(Frame(command: 0x401E, payload: [1, 99]))
    #expect(state == BudsState())
}

@Test func readsChargingFlag() {
    var state = BudsState()
    state.apply(Frame(command: 0xE001, payload: [1, 4, 0x80 | 42]))
    #expect(state.battery?.cells[.chargingCase] == .init(percent: 42, isCharging: true))
}
