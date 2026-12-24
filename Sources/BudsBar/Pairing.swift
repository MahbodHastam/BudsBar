import BudsProtocol
import Foundation
import IOBluetooth

/// Searches for supported buds in pairing mode and pairs with the first match.
final class Pairing: NSObject, IOBluetoothDeviceInquiryDelegate, IOBluetoothDevicePairDelegate {
    enum Outcome {
        case paired(IOBluetoothDevice, any BudsDriver)
        case notFound
        case failed
    }

    private static let searchSeconds: UInt8 = 30
    private static let pairTimeout: TimeInterval = 40

    private var onFinish: ((Outcome) -> Void)?
    private var inquiry: IOBluetoothDeviceInquiry?
    private var pair: IOBluetoothDevicePair?
    private var driver: (any BudsDriver)?

    init(onFinish: @escaping (Outcome) -> Void) {
        self.onFinish = onFinish
    }

    func start() {
        guard let inquiry = IOBluetoothDeviceInquiry(delegate: self) else {
            finish(.failed)
            return
        }
        self.inquiry = inquiry
        inquiry.inquiryLength = Self.searchSeconds
        inquiry.updateNewDeviceNames = true
        if inquiry.start() != kIOReturnSuccess { finish(.failed) }
    }

    func cancel() {
        onFinish = nil
        inquiry?.stop()
        pair?.stop()
    }

    private func finish(_ outcome: Outcome) {
        let callback = onFinish
        cancel()
        callback?(outcome)
    }

    private func consider(_ device: IOBluetoothDevice?) {
        guard onFinish != nil, pair == nil, let device,
              let driver = Drivers.matching(bluetoothName: device.name) else { return }
        guard let pair = IOBluetoothDevicePair(device: device) else {
            finish(.failed)
            return
        }
        self.pair = pair
        self.driver = driver
        pair.delegate = self
        inquiry?.stop()
        guard pair.start() == kIOReturnSuccess else {
            finish(.failed)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pairTimeout) { [weak self] in
            self?.finish(.failed)
        }
    }

    // MARK: IOBluetooth callbacks

    func deviceInquiryDeviceFound(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!) {
        DispatchQueue.main.async { [self] in consider(device) }
    }

    func deviceInquiryDeviceNameUpdated(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!, devicesRemaining: UInt32) {
        DispatchQueue.main.async { [self] in consider(device) }
    }

    func deviceInquiryComplete(_ sender: IOBluetoothDeviceInquiry!, error: IOReturn, aborted: Bool) {
        DispatchQueue.main.async { [self] in
            if pair == nil { finish(error == kIOReturnSuccess ? .notFound : .failed) }
        }
    }

    func devicePairingUserConfirmationRequest(_ sender: Any!, numericValue: BluetoothNumericValue) {
        // The buds have no display to compare a number with, and the user asked for this pairing.
        pair?.replyUserConfirmation(true)
    }

    func devicePairingFinished(_ sender: Any!, error: IOReturn) {
        DispatchQueue.main.async { [self] in
            guard let device = pair?.device(), let driver else { return }
            finish(error == kIOReturnSuccess ? .paired(device, driver) : .failed)
        }
    }
}
