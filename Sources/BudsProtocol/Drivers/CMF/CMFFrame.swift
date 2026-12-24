/// One message on the CMF buds' control channel:
/// `55 60 01 | command (LE16) | payload length (LE16) | operation | payload | CRC16 (LE16)`
struct CMFFrame: Equatable, Sendable {
    var command: UInt16
    var operation: UInt8
    var payload: [UInt8]

    static let header: [UInt8] = [0x55, 0x60, 0x01]
    /// Starts the frames the buds send on their own, such as a setting that just changed.
    static let notificationHeader: [UInt8] = [0x55, 0x20, 0x01]
    static let prefixLength = 8
    static let maxPayload = 1024

    init(command: UInt16, operation: UInt8 = 0, payload: [UInt8] = []) {
        self.command = command
        self.operation = operation
        self.payload = payload
    }

    var encoded: [UInt8] {
        var bytes = Self.header
        bytes += littleEndian(command)
        bytes += littleEndian(UInt16(payload.count))
        bytes.append(operation)
        bytes += payload
        return bytes + littleEndian(crc16(bytes))
    }
}

/// Reassembles frames from RFCOMM data, which can arrive split or merged.
struct CMFFrameDecoder {
    private var buffer: [UInt8] = []

    init() {}

    mutating func feed(_ bytes: [UInt8]) -> [CMFFrame] {
        buffer += bytes
        var frames: [CMFFrame] = []
        while let start = buffer.firstIndex(of: CMFFrame.header[0]) {
            buffer.removeFirst(start)
            guard buffer.count >= CMFFrame.prefixLength else { return frames }
            let length = Int(word(at: 5))
            let header = Array(buffer[0..<3])
            guard header == CMFFrame.header || header == CMFFrame.notificationHeader, length <= CMFFrame.maxPayload else {
                buffer.removeFirst()
                continue
            }
            let bodyEnd = CMFFrame.prefixLength + length
            guard buffer.count >= bodyEnd + 2 else { return frames }
            guard crc16(buffer[0..<bodyEnd]) == word(at: bodyEnd) else {
                buffer.removeFirst()
                continue
            }
            frames.append(CMFFrame(command: word(at: 3), operation: buffer[7],
                                payload: Array(buffer[CMFFrame.prefixLength..<bodyEnd])))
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
