/// One message on the buds' control channel:
/// `55 60 01 | command (LE16) | payload length (LE16) | operation | payload | CRC16 (LE16)`
public struct Frame: Equatable, Sendable {
    public var command: UInt16
    public var operation: UInt8
    public var payload: [UInt8]

    static let header: [UInt8] = [0x55, 0x60, 0x01]
    /// Starts the frames the buds send on their own, such as a setting that just changed.
    static let notificationHeader: [UInt8] = [0x55, 0x20, 0x01]
    static let prefixLength = 8
    static let maxPayload = 1024

    public init(command: UInt16, operation: UInt8 = 0, payload: [UInt8] = []) {
        self.command = command
        self.operation = operation
        self.payload = payload
    }

    public var encoded: [UInt8] {
        var bytes = Self.header
        bytes += littleEndian(command)
        bytes += littleEndian(UInt16(payload.count))
        bytes.append(operation)
        bytes += payload
        return bytes + littleEndian(crc16(bytes))
    }
}

/// Reassembles frames from RFCOMM data, which can arrive split or merged.
public struct FrameDecoder {
    private var buffer: [UInt8] = []

    public init() {}

    public mutating func feed(_ bytes: [UInt8]) -> [Frame] {
        buffer += bytes
        var frames: [Frame] = []
        while let start = buffer.firstIndex(of: Frame.header[0]) {
            buffer.removeFirst(start)
            guard buffer.count >= Frame.prefixLength else { return frames }
            let length = Int(word(at: 5))
            let header = Array(buffer[0..<3])
            guard header == Frame.header || header == Frame.notificationHeader, length <= Frame.maxPayload else {
                buffer.removeFirst()
                continue
            }
            let bodyEnd = Frame.prefixLength + length
            guard buffer.count >= bodyEnd + 2 else { return frames }
            guard crc16(buffer[0..<bodyEnd]) == word(at: bodyEnd) else {
                buffer.removeFirst()
                continue
            }
            frames.append(Frame(command: word(at: 3), operation: buffer[7],
                                payload: Array(buffer[Frame.prefixLength..<bodyEnd])))
            buffer.removeFirst(bodyEnd + 2)
        }
        buffer.removeAll()
        return frames
    }

    private func word(at index: Int) -> UInt16 {
        UInt16(buffer[index]) | UInt16(buffer[index + 1]) << 8
    }
}

private func littleEndian(_ value: UInt16) -> [UInt8] {
    [UInt8(value & 0xFF), UInt8(value >> 8)]
}

/// CRC-16/MODBUS.
func crc16(_ bytes: some Sequence<UInt8>) -> UInt16 {
    var crc: UInt16 = 0xFFFF
    for byte in bytes {
        crc ^= UInt16(byte)
        for _ in 0..<8 {
            crc = crc & 1 == 1 ? (crc >> 1) ^ 0xA001 : crc >> 1
        }
    }
    return crc
}
