/// One message on the Soundcore control channel:
/// `direction (5 bytes) | command (2 bytes) | total length (LE16) | payload | checksum`
/// The checksum is the sum of all bytes before it.
struct SoundcoreFrame: Equatable, Sendable {
    /// Both command bytes, in the order they are sent.
    var command: UInt16
    var payload: [UInt8]

    static let requestHeader: [UInt8] = [0x08, 0xEE, 0x00, 0x00, 0x00]
    static let replyHeader: [UInt8] = [0x09, 0xFF, 0x00, 0x00, 0x01]
    static let prefixLength = 9
    static let maxLength = 1024

    init(command: UInt16, payload: [UInt8] = []) {
        self.command = command
        self.payload = payload
    }

    var encoded: [UInt8] { encoded(header: Self.requestHeader) }

    func encoded(header: [UInt8]) -> [UInt8] {
        let length = Self.prefixLength + payload.count + 1
        let bytes = header + [UInt8(command >> 8), UInt8(command & 0xFF), UInt8(length & 0xFF), UInt8(length >> 8)] + payload
        return bytes + [checksum(bytes)]
    }
}

/// Reassembles replies from RFCOMM data, which can arrive split or merged.
struct SoundcoreFrameDecoder {
    private var buffer: [UInt8] = []

    mutating func feed(_ bytes: [UInt8]) -> [SoundcoreFrame] {
        buffer += bytes
        var frames: [SoundcoreFrame] = []
        while let start = buffer.firstIndex(of: SoundcoreFrame.replyHeader[0]) {
            buffer.removeFirst(start)
            guard buffer.count >= SoundcoreFrame.prefixLength else { return frames }
            let length = Int(buffer[7]) | Int(buffer[8]) << 8
            guard Array(buffer[0..<5]) == SoundcoreFrame.replyHeader,
                  (SoundcoreFrame.prefixLength + 1...SoundcoreFrame.maxLength).contains(length) else {
                buffer.removeFirst()
                continue
            }
            guard buffer.count >= length else { return frames }
            guard checksum(buffer[0..<length - 1]) == buffer[length - 1] else {
                buffer.removeFirst()
                continue
            }
            frames.append(SoundcoreFrame(command: UInt16(buffer[5]) << 8 | UInt16(buffer[6]),
                                         payload: Array(buffer[SoundcoreFrame.prefixLength..<length - 1])))
            buffer.removeFirst(length)
        }
        buffer.removeAll()
        return frames
    }
}

private func checksum(_ bytes: some Sequence<UInt8>) -> UInt8 {
    bytes.reduce(0, &+)
}
