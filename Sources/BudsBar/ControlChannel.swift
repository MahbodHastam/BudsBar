import BudsProtocol
import Foundation
import IOBluetooth

/// One attempt at the buds' RFCOMM control channel. It is never reused, so a late
/// callback from an old attempt cannot disturb a new one.
final class ControlChannel: NSObject, IOBluetoothRFCOMMChannelDelegate {
    private static let serviceUUID: [UInt8] = [
        0xAE, 0xAC, 0x4A, 0x03, 0xDF, 0xF5, 0x49, 0x8F, 0x84, 0x3A, 0x34, 0x48, 0x7C, 0xF1, 0x33, 0xEB,
    ]
    /// macOS does not always report a refused channel, so do not wait long before retrying.
    private static let openTimeout: TimeInterval = 6
    private static let replyTimeout: TimeInterval = 1
    /// The buds drop requests that arrive back to back.
    private static let requestGap: TimeInterval = 0.12

    var onOpen: (() -> Void)?
    var onFrame: ((Frame) -> Void)?
    /// Called once, when the channel closes or cannot be opened.
    var onEnd: (() -> Void)?

    private let device: IOBluetoothDevice
    private var channel: IOBluetoothRFCOMMChannel?
    private var decoder = FrameDecoder()
    /// Changes go ahead of queries, so a click never waits for a refresh.
    private var changes: [Request] = []
    private var queries: [Request] = []
    private var pending: Request?
    private var operation: UInt8 = 0
    private var isOpen = false
    private var hasEnded = false

    private struct Request {
        var frame: Frame
        var onFinish: (() -> Void)?
    }

    init(device: IOBluetoothDevice) {
        self.device = device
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
    func refresh(_ query: Query) {
        guard isOpen, !queries.contains(where: { $0.frame.command == query.rawValue }) else { return }
        queries.append(Request(frame: query.frame))
        sendNext()
    }

    /// Sends a frame that the user is waiting for. `onFinish` runs after the reply, or when it is overdue.
    func send(_ frame: Frame, onFinish: @escaping () -> Void) {
        guard isOpen else { return }
        changes.append(Request(frame: frame, onFinish: onFinish))
        sendNext()
    }

    // MARK: Requests

    private func sendNext() {
        guard isOpen, pending == nil, !(changes.isEmpty && queries.isEmpty), let channel else { return }
        var request = changes.isEmpty ? queries.removeFirst() : changes.removeFirst()
        operation = operation % 250 + 1
        request.frame.operation = operation
        pending = request

        var bytes = request.frame.encoded
        guard channel.writeSync(&bytes, length: UInt16(bytes.count)) == kIOReturnSuccess else {
            end()
            return
        }
        let sent = operation
        after(Self.replyTimeout) { $0.finishRequest(sent) }
    }

    private func finishRequest(_ finished: UInt8) {
        guard pending?.frame.operation == finished else { return }
        let onFinish = pending?.onFinish
        pending?.onFinish = nil
        onFinish?()
        after(Self.requestGap) { channel in
            guard channel.pending?.frame.operation == finished else { return }
            channel.pending = nil
            channel.sendNext()
        }
    }

    // MARK: Opening and closing

    private func channelID() -> BluetoothRFCOMMChannelID? {
        let uuid = IOBluetoothSDPUUID(bytes: Self.serviceUUID, length: Self.serviceUUID.count)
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
            for frame in decoder.feed(bytes) {
                onFrame?(frame)
                // A reply repeats the request's command with the top bit cleared.
                if let request = pending?.frame, frame.command == request.command & 0x7FFF { finishRequest(request.operation) }
            }
        }
    }

    func rfcommChannelClosed(_ channel: IOBluetoothRFCOMMChannel!) {
        DispatchQueue.main.async { [self] in end() }
    }
}
