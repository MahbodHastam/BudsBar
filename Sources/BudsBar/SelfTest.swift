import AppKit
import BudsProtocol

/// `BudsBar --self-test`: writes every setting to the connected buds, checks what they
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
        guard buds.status == .ready, let driver = buds.driver else { return false }
        return driver.settings.allSatisfy(buds.state.hasReported)
    }

    /// Tests the settings that the buds have reported, which are all the ones their driver supports.
    @MainActor private func testSettings() async {
        guard let driver = buds.driver else { return }
        let original = buds.state
        print("model: \(driver.name)")
        print("original: \(original)")

        if original.noiseMode != nil {
            for option in NoiseStrength.allCases {
                await set(.noiseMode(.cancelling(option))) { $0.noiseMode == .cancelling(option) && $0.noiseStrength == option }
            }
            await set(.noiseMode(.transparency))
            await set(.noiseMode(.normal))
        }
        if original.ultraBass != nil {
            for level in UltraBass.levels { await set(.ultraBass(UltraBass(level: level))) }
            await set(.ultraBass(UltraBass(isOn: false, rawLevel: 10)))
        }
        if let isOn = original.lowLag { await set(.lowLag(!isOn)) }
        if let isOn = original.spatialAudio { await set(.spatialAudio(!isOn)) }
        if let isOn = original.inEarDetection { await set(.inEarDetection(!isOn)) }
        var selected: SoundProfile?
        for option in SoundProfile.allCases {
            guard let changes = driver.soundProfiles[option] else { continue }
            changes.forEach(buds.apply)
            await check("soundProfile(\(option))", timeout: 4) { self.isIdle && driver.soundProfile(in: self.buds.state) == option }
            selected = option
        }
        if let selected {
            // Toggling the selected profile clears it.
            buds.toggle(selected)
            await check("profile cleared", timeout: 4) { self.isIdle && driver.soundProfile(in: self.buds.state) == nil }
        }

        print("restoring")
        if let isOn = original.inEarDetection { await set(.inEarDetection(isOn)) }
        if let isOn = original.spatialAudio { await set(.spatialAudio(isOn)) }
        if let curve = original.equalizerCurve { await set(.equalizerCurve(curve)) }
        if let preset = original.equalizerPreset { await set(.equalizerPreset(preset)) }
        if let isOn = original.lowLag { await set(.lowLag(isOn)) }
        if let bass = original.ultraBass { await set(.ultraBass(bass)) }
        if let strength = original.noiseStrength { await set(.noiseMode(.cancelling(strength))) { $0.noiseStrength == strength } }
        if let mode = original.noiseMode { await set(.noiseMode(mode)) }
        print("final: \(buds.state)")
    }

    private var isIdle: Bool { buds.pending.isEmpty }

    @MainActor private func set(_ change: Change) async {
        await set(change) { $0.reflects(change) }
    }

    @MainActor private func set(_ change: Change, expect: @escaping (BudsState) -> Bool) async {
        // Opening the panel starts a refresh, so test changes the way a quick click makes them.
        buds.refresh()
        buds.apply(change)
        await check("\(change)", timeout: 4) { self.isIdle && expect(self.buds.state) }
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
