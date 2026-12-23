import AppKit
import BudsProtocol

/// `CMFBudsBar --self-test`: writes every setting to the connected buds, checks what they
/// report back, and restores the original settings. Add `--reconnect` to also test
/// disconnecting and connecting.
final class SelfTest {
    private let buds: BudsConnection
    private var failures = 0

    init(buds: BudsConnection) {
        self.buds = buds
    }

    func run(reconnect: Bool) {
        Task { @MainActor in
            await check("settings loaded", timeout: 30) { self.isLoaded }
            guard failures == 0 else { finish() }
            if reconnect {
                buds.disconnect()
                await check("disconnected", timeout: 12) { self.buds.status == .disconnected }
                try? await Task.sleep(for: .seconds(4))
                await check("stays disconnected", timeout: 0) { self.buds.status == .disconnected }
                buds.connect()
                await check("reconnected, settings loaded", timeout: 40) { self.isLoaded }
                guard failures == 0 else { finish() }
            }
            await testSettings()
            finish()
        }
    }

    private var isLoaded: Bool {
        let state = buds.state
        return buds.status == .ready && state.noiseMode != nil && state.ultraBass != nil && state.lowLag != nil
            && state.equalizerPreset != nil && state.equalizerCurve != nil
            && state.spatialAudio != nil && state.inEarDetection != nil
    }

    @MainActor private func testSettings() async {
        guard let mode = buds.state.noiseMode, let bass = buds.state.ultraBass, let lowLag = buds.state.lowLag,
              let preset = buds.state.equalizerPreset, let curve = buds.state.equalizerCurve,
              let spatial = buds.state.spatialAudio, let inEar = buds.state.inEarDetection else { return }
        let strength = buds.state.noiseStrength
        print("original: \(buds.state)")

        for option in NoiseStrength.allCases {
            await set(.noiseMode(.cancelling(option))) { $0.noiseMode == .cancelling(option) && $0.noiseStrength == option }
        }
        await set(.noiseMode(.transparency)) { $0.noiseMode == .transparency && $0.noiseStrength == .adaptive }
        await set(.noiseMode(.normal)) { $0.noiseMode == .normal }
        for level in UltraBass.levels {
            await set(.ultraBass(UltraBass(level: level))) { $0.ultraBass == UltraBass(level: level) }
        }
        let off = UltraBass(isOn: false, rawLevel: 10)
        await set(.ultraBass(off)) { $0.ultraBass == off }
        await set(.lowLag(!lowLag)) { $0.lowLag == !lowLag }
        await set(.spatialAudio(!spatial)) { $0.spatialAudio == !spatial }
        await set(.inEarDetection(!inEar)) { $0.inEarDetection == !inEar }
        for option in SoundProfile.allCases {
            option.changes.forEach(buds.apply)
            await check("soundProfile(\(option))", timeout: 4) { self.buds.pending.isEmpty && self.buds.state.soundProfile == option }
        }
        // Treble is selected now, so toggling it clears the profile.
        buds.toggle(.treble)
        await check("profile cleared", timeout: 4) { self.buds.pending.isEmpty && self.buds.state.soundProfile == nil }

        print("restoring")
        await set(.inEarDetection(inEar)) { $0.inEarDetection == inEar }
        await set(.spatialAudio(spatial)) { $0.spatialAudio == spatial }
        await set(.equalizerCurve(curve)) { $0.equalizerCurve == curve }
        await set(.equalizerPreset(preset)) { $0.equalizerPreset == preset }
        await set(.lowLag(lowLag)) { $0.lowLag == lowLag }
        await set(.ultraBass(bass)) { $0.ultraBass == bass }
        if let strength { await set(.noiseMode(.cancelling(strength))) { $0.noiseStrength == strength } }
        await set(.noiseMode(mode)) { $0.noiseMode == mode }
        print("final: \(buds.state)")
    }

    @MainActor private func set(_ change: Change, expect: @escaping (BudsState) -> Bool) async {
        // Opening the panel starts a refresh, so test changes the way a quick click makes them.
        buds.refresh()
        buds.apply(change)
        await check("\(change)", timeout: 4) { self.buds.pending.isEmpty && expect(self.buds.state) }
    }

    @MainActor private func check(_ name: String, timeout: TimeInterval, _ condition: () -> Bool) async {
        let start = Date()
        let deadline = start.addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        let passed = condition()
        if !passed { failures += 1 }
        let elapsed = Int(Date().timeIntervalSince(start) * 1000)
        print("\(passed ? "PASS" : "FAIL") \(elapsed) ms \(name)\(passed ? "" : " (status \(buds.status), \(buds.state))")")
    }

    private func finish() -> Never {
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        buds.stop()
        exit(failures == 0 ? 0 : 1)
    }
}
