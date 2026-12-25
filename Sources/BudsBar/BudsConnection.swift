import AppKit
import BudsProtocol
import CoreBluetooth
import IOBluetooth

/// Owns the link to the buds: pairing, connecting, the control channel and the reported settings.
final class BudsConnection: NSObject, ObservableObject, CBCentralManagerDelegate {
    enum Status: Equatable {
        case starting
        case notAllowed
        case bluetoothOff
        case notPaired
        case searching
        case disconnected
        case connecting
        /// Audio is connected but the settings are not reachable yet.
        case waitingForControls
        case ready
        case disconnecting
    }

    private static let savedAddressKey = "BudsAddress"
    private static let savedModelKey = "BudsModel"
    private static let ownEqualizerKey = "OwnEqualizer"
    private static let connectTimeout: TimeInterval = 25
    /// The buds refuse a control channel that is opened right after they connect.
    private static let settleDelay: TimeInterval = 1.5
    private static let retryDelays: [TimeInterval] = [1, 2, 5, 10, 30]

    @Published private(set) var status = Status.starting
    /// The model of the paired buds.
    @Published private(set) var driver: (any BudsDriver)?
    @Published private(set) var state = BudsState()
    /// Changes that the buds have not confirmed yet, by the setting they affect.
    @Published private(set) var pending: [Setting: Change] = [:]
    /// The last thing that went wrong, until the next attempt.
    @Published private(set) var problem: String?

    private var central: CBCentralManager?
    private var device: IOBluetoothDevice?
    private var channel: ControlChannel?
    private var pairing: Pairing?
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotification: IOBluetoothUserNotification?
    private var failedOpens = 0
    /// Bumped on every new connect or disconnect, so older timers do nothing.
    private var attempt = 0

    /// Creating the central is what makes macOS ask for Bluetooth access.
    func start() {
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func stop() {
        pairing?.cancel()
        channel?.close()
        channel = nil
    }

    // MARK: User actions

    func connect() {
        guard isPoweredOn, status == .disconnected, let device else { return }
        attempt += 1
        problem = nil
        status = .connecting
        guard device.openConnection(self) == kIOReturnSuccess else {
            connectFailed()
            return
        }
        let current = attempt
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.connectTimeout) { [weak self] in
            guard let self, self.attempt == current, self.status == .connecting else { return }
            self.connectFailed()
        }
    }

    func disconnect() {
        guard let device, device.isConnected() else { return }
        attempt += 1
        problem = nil
        dropChannel()
        status = .disconnecting
        let result = device.closeConnection()
        let current = attempt
        DispatchQueue.main.asyncAfter(deadline: .now() + (result == kIOReturnSuccess ? 8 : 0)) { [weak self] in
            guard let self, self.attempt == current, self.status == .disconnecting else { return }
            if device.isConnected() { self.problem = "Could not disconnect" }
            self.evaluate()
        }
    }

    func pair() {
        guard isPoweredOn, status == .notPaired else { return }
        problem = nil
        status = .searching
        let pairing = Pairing { [weak self] outcome in
            guard let self else { return }
            self.pairing = nil
            switch outcome {
            case .paired(let device, let driver):
                self.adopt(device, driver: driver)
                self.status = .disconnected
                if device.isConnected() { self.evaluate() } else { self.connect() }
            case .notFound:
                self.problem = "Buds not found. Are they in pairing mode?"
                self.status = .notPaired
            case .failed:
                self.problem = "Pairing failed"
                self.status = .notPaired
            }
        }
        self.pairing = pairing
        pairing.start()
    }

    func cancelPairing() {
        pairing?.cancel()
        pairing = nil
        if status == .searching { status = .notPaired }
    }

    /// Ignored while an earlier change to the same setting is unconfirmed.
    func apply(_ change: Change) {
        let setting = change.setting
        guard status == .ready, pending[setting] == nil, let driver else { return }
        pending[setting] = change
        write(change, writesLeft: driver.writesPerChange)
    }

    private func write(_ change: Change, writesLeft: Int) {
        let setting = change.setting
        channel?.send(.write(change)) { [weak self] answered in
            guard let self else { return }
            let isStored = answered.map { self.driver?.acknowledge($0, updating: &self.state) == true } ?? false
            // Other buds normally report the new value before they acknowledge the change.
            if self.state.reflects(change) {
                self.pending[setting] = nil
                return
            }
            if isStored, writesLeft > 1 {
                self.write(change, writesLeft: writesLeft - 1)
                return
            }
            self.channel?.send(.read(setting)) { [weak self] _ in
                guard let self else { return }
                if writesLeft > 1, !self.state.reflects(change) {
                    self.write(change, writesLeft: writesLeft - 1)
                } else {
                    self.pending[setting] = nil
                }
            }
        }
    }

    /// Selects a profile, or clears it and brings back the equalizer used before any profile.
    func toggle(_ profile: SoundProfile) {
        guard let driver, let profileChanges = driver.soundProfiles[profile], let current = state.equalizer,
              pending[.equalizerPreset] == nil, pending[.equalizerCurve] == nil else { return }
        let changes: [Change]
        let selected = driver.soundProfile(in: state)
        if selected == profile {
            changes = ownEqualizer?.changes ?? driver.flatSound
        } else {
            if selected == nil { ownEqualizer = current }
            changes = profileChanges
        }
        changes.forEach(apply)
    }

    /// The equalizer from before a profile was selected, as [preset, bass, mid, treble].
    private var ownEqualizer: Equalizer? {
        get {
            guard let values = UserDefaults.standard.array(forKey: Self.ownEqualizerKey) as? [Double], values.count == 4,
                  let preset = UInt8(exactly: values[0]) else { return nil }
            let gains = values.dropFirst().map(Float.init)
            return Equalizer(preset: preset, curve: EqualizerCurve(bass: gains[0], mid: gains[1], treble: gains[2]))
        }
        set {
            let values = newValue.map { [Double($0.preset), Double($0.curve.bass), Double($0.curve.mid), Double($0.curve.treble)] }
            UserDefaults.standard.set(values, forKey: Self.ownEqualizerKey)
        }
    }

    func refresh() {
        if status == .notPaired || status == .disconnected { evaluate() }
        for setting in Setting.allCases where driver?.settings.contains(setting) == true { channel?.refresh(setting) }
    }

    // MARK: Tracking the device

    private var isPoweredOn: Bool { central?.state == .poweredOn }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if connectNotification == nil {
                connectNotification = IOBluetoothDevice.register(
                    forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
            }
            evaluate()
        case .unauthorized:
            leave(for: .notAllowed)
        case .poweredOff, .unsupported:
            leave(for: .bluetoothOff)
        default:
            break
        }
    }

    private func leave(for status: Status) {
        attempt += 1
        cancelPairing()
        dropChannel()
        self.status = status
    }

    /// Matches the status to what macOS says about the buds right now.
    private func evaluate() {
        guard isPoweredOn, status != .searching else { return }
        if let paired = pairedBuds() {
            if paired.device.addressString != device?.addressString { adopt(paired.device, driver: paired.driver) }
        } else {
            device = nil
            driver = nil
        }
        guard let device else {
            dropChannel()
            status = .notPaired
            return
        }
        if device.isConnected() {
            openChannel()
        } else {
            dropChannel()
            status = .disconnected
        }
    }

    private var currentBuds: (device: IOBluetoothDevice, driver: any BudsDriver)? {
        guard let device, let driver else { return nil }
        return (device, driver)
    }

    /// Prefers the buds used last, so they are still found after being renamed.
    private func pairedBuds() -> (device: IOBluetoothDevice, driver: any BudsDriver)? {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        let saved = UserDefaults.standard.string(forKey: Self.savedAddressKey)
        if let device = paired.first(where: { $0.addressString == saved }) {
            // Version 1.0.0 did not save the model, because it only supported this one.
            let driver = Drivers.named(UserDefaults.standard.string(forKey: Self.savedModelKey))
                ?? Drivers.matching(bluetoothName: device.name) ?? CMFBuds2Plus()
            return (device, driver)
        }
        for device in paired {
            if let driver = Drivers.matching(bluetoothName: device.name) { return (device, driver) }
        }
        return nil
    }

    private func adopt(_ device: IOBluetoothDevice, driver: any BudsDriver) {
        self.device = device
        self.driver = driver
        // Preset numbers mean something else on another model.
        if let model = UserDefaults.standard.string(forKey: Self.savedModelKey), model != driver.name { ownEqualizer = nil }
        UserDefaults.standard.set(driver.name, forKey: Self.savedModelKey)
        UserDefaults.standard.set(device.addressString, forKey: Self.savedAddressKey)
        disconnectNotification?.unregister()
        disconnectNotification = device.register(
            forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
    }

    private func connectFailed() {
        problem = "Could not connect. Are the buds out of the case?"
        status = .disconnected
        evaluate()
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification!, device connected: IOBluetoothDevice!) {
        DispatchQueue.main.async { [self] in
            guard status != .searching, let connected, let known = currentBuds ?? pairedBuds(),
                  connected.addressString == known.device.addressString else { return }
            attempt += 1
            failedOpens = 0
            problem = nil
            adopt(connected, driver: known.driver)
            openChannelWhenSettled()
        }
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification!, device gone: IOBluetoothDevice!) {
        DispatchQueue.main.async { [self] in
            guard gone?.addressString == device?.addressString, status != .searching else { return }
            attempt += 1
            dropChannel()
            evaluate()
        }
    }

    @objc func connectionComplete(_ connected: IOBluetoothDevice!, status result: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard status == .connecting else { return }
            if result == kIOReturnSuccess { openChannelWhenSettled() } else { connectFailed() }
        }
    }

    // MARK: Control channel

    private func openChannelWhenSettled() {
        status = .waitingForControls
        let current = attempt
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self] in
            guard let self, self.attempt == current, self.status == .waitingForControls else { return }
            self.evaluate()
        }
    }

    private func openChannel() {
        guard channel == nil, let device, let driver else { return }
        status = .waitingForControls
        let channel = ControlChannel(device: device, driver: driver)
        self.channel = channel
        channel.onOpen = { [weak self] in
            guard let self else { return }
            self.failedOpens = 0
            self.problem = nil
            self.status = .ready
            self.refresh()
        }
        var decoder = driver.makeDecoder()
        channel.onReceive = { [weak self] bytes in
            guard let self else { return [] }
            return decoder.receive(bytes, updating: &self.state)
        }
        channel.currentState = { [weak self] in self?.state ?? BudsState() }
        channel.onEnd = { [weak self] in self?.channelEnded() }
        channel.open()
    }

    private func dropChannel() {
        channel?.close()
        channel = nil
        failedOpens = 0
        state = BudsState()
        pending = [:]
    }

    /// The buds can take a few seconds to accept a control connection after waking.
    private func channelEnded() {
        channel = nil
        state = BudsState()
        pending = [:]
        guard device?.isConnected() == true else {
            evaluate()
            return
        }
        status = .waitingForControls
        let delay = Self.retryDelays[min(failedOpens, Self.retryDelays.count - 1)]
        failedOpens += 1
        if failedOpens >= 3 { problem = "Close other apps that control the buds" }
        let current = attempt
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.attempt == current, self.status == .waitingForControls else { return }
            self.evaluate()
        }
    }
}
