import BudsProtocol
import Foundation
import IOBluetooth

/// One attempt at the buds' RFCOMM control channel. It is never reused, so a late
/// callback from an old attempt cannot disturb a new one.
final class ControlChannel: NSObject, IOBluetoothRFCOMMChannelDelegate {
    /// macOS does not always report a refused channel, so do not wait long before retrying.
    private static let openTimeout: TimeInterval = 6
    private static let replyTimeout: TimeInterval = 1
    /// The buds drop requests that arrive back to back.
    private static let requestGap: TimeInterval = 0.12

    var onOpen: (() -> Void)?
    /// Handles received data and returns the reply IDs in it.
    var onReceive: (([UInt8]) -> [UInt16])?
    /// What the buds last reported, which some drivers need to write a setting.
    var currentState: () -> BudsState = { BudsState() }
    /// Called once, when the channel closes or cannot be opened.
    var onEnd: (() -> Void)?

    private let device: IOBluetoothDevice
    private let driver: any BudsDriver
    private var channel: IOBluetoothRFCOMMChannel?
    /// Changes go ahead of queries, so a click never waits for a refresh.
    private var changes: [Queued] = []
    private var queries: [Queued] = []
    private var pending: Sent?
    private var sequence: UInt8 = 0
    private var isOpen = false
    private var hasEnded = false

    private struct Queued {
        var request: Request
        var replyID: UInt16
        var onFinish: ((Packet?) -> Void)?
    }

    private struct Sent {
        var sequence: UInt8
        var packet: Packet
        var onFinish: ((Packet?) -> Void)?
    }

    init(device: IOBluetoothDevice, driver: any BudsDriver) {
        self.device = device
        self.driver = driver
    }

    func open() {
        after(Self.openTimeout) { channel in
            if !channel.isOpen { channel.end() }
        }
        if let id = channelID() {
            open(id)
        } else if device.performSDPQuery(self) != kIOReturnSuccess {
            end()
        }
    }

    func close() {
        onEnd = nil
        end()
    }

    /// Reads a setting when nothing more urgent is waiting.
    func refresh(_ setting: Setting) {
        guard isOpen, let replyID = driver.packet(for: .read(setting), sequence: 1, state: currentState())?.replyID,
              !queries.contains(where: { $0.replyID == replyID }) else { return }
        queries.append(Queued(request: .read(setting), replyID: replyID))
        sendNext()
    }

    /// Sends a request that the user is waiting for. `onFinish` runs with the packet that the buds
    /// replied to, or with nil when the reply is overdue or nothing was sent.
    func send(_ request: Request, onFinish: @escaping (Packet?) -> Void) {
        guard isOpen else { return }
        guard let replyID = driver.packet(for: request, sequence: 1, state: currentState())?.replyID else {
            onFinish(nil)
            return
        }
        changes.append(Queued(request: request, replyID: replyID, onFinish: onFinish))
        sendNext()
    }

    // MARK: Requests

    private func sendNext() {
        guard isOpen, pending == nil, !(changes.isEmpty && queries.isEmpty), let channel else { return }
        let next = changes.isEmpty ? queries.removeFirst() : changes.removeFirst()
        sequence = sequence % 250 + 1
        // Requests without a packet are not queued, but the state can change while one waits.
        guard let packet = driver.packet(for: next.request, sequence: sequence, state: currentState()) else {
            next.onFinish?(nil)
            sendNext()
            return
        }
        pending = Sent(sequence: sequence, packet: packet, onFinish: next.onFinish)

        var bytes = packet.bytes
        guard channel.writeSync(&bytes, length: UInt16(bytes.count)) == kIOReturnSuccess else {
            end()
            return
        }
        let sent = sequence
        after(Self.replyTimeout) { $0.finishRequest(sent, isAnswered: false) }
    }

    private func finishRequest(_ finished: UInt8, isAnswered: Bool) {
        guard let sent = pending, sent.sequence == finished else { return }
        pending?.onFinish = nil
        sent.onFinish?(isAnswered ? sent.packet : nil)
        after(Self.requestGap) { channel in
            guard channel.pending?.sequence == finished else { return }
            channel.pending = nil
            channel.sendNext()
        }
    }

    // MARK: Opening and closing

    private func channelID() -> BluetoothRFCOMMChannelID? {
        let uuid = IOBluetoothSDPUUID(bytes: driver.serviceUUID, length: driver.serviceUUID.count)
        for case let record as IOBluetoothSDPServiceRecord in device.services ?? [] {
            var id: BluetoothRFCOMMChannelID = 0
            if record.hasService(from: [uuid as Any]), record.getRFCOMMChannelID(&id) == kIOReturnSuccess {
                return id
            }
        }
        return nil
    }

    private func open(_ id: BluetoothRFCOMMChannelID) {
        var opened: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&opened, withChannelID: id, delegate: self)
        channel = opened
        if result != kIOReturnSuccess { end() }
    }

    private func end() {
        guard !hasEnded else { return }
        hasEnded = true
        isOpen = false
        changes.removeAll()
        queries.removeAll()
        pending = nil
        channel?.setDelegate(nil)
        channel?.close()
        channel = nil
        onEnd?()
        onEnd = nil
    }

    private func after(_ delay: TimeInterval, _ action: @escaping (ControlChannel) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.hasEnded else { return }
            action(self)
        }
    }

    // MARK: IOBluetooth callbacks

    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard !hasEnded, !isOpen, channel == nil else { return }
            if status == kIOReturnSuccess, let id = channelID() { open(id) } else { end() }
        }
    }

    func rfcommChannelOpenComplete(_ opened: IOBluetoothRFCOMMChannel!, status: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard !hasEnded else {
                opened?.close()
                return
            }
            guard status == kIOReturnSuccess, let opened else {
                end()
                return
            }
            channel = opened
            isOpen = true
            onOpen?()
        }
    }

    func rfcommChannelData(_ channel: IOBluetoothRFCOMMChannel!, data: UnsafeMutableRawPointer!, length: Int) {
        guard let data, length > 0 else { return }
        let bytes = [UInt8](UnsafeRawBufferPointer(start: data, count: length))
        DispatchQueue.main.async { [self] in
            guard !hasEnded else { return }
            let replies = onReceive?(bytes) ?? []
            if let pending, replies.contains(pending.packet.replyID) { finishRequest(pending.sequence, isAnswered: true) }
        }
    }

    func rfcommChannelClosed(_ channel: IOBluetoothRFCOMMChannel!) {
        DispatchQueue.main.async { [self] in end() }
    }
}
