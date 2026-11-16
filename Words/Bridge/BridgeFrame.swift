import Foundation

/// Native Messaging framing: four bytes of length in the byte order of the
/// machine (little-endian on every Mac this app runs on), then that many bytes
/// of JSON in UTF-8.
///
/// Foundation only, so the checks can run it without a window and the broker
/// can be built as a bare command-line tool.
nonisolated enum BridgeFrame {

    /// What the broker sends to the browser at most. Chrome drops the port above
    /// about 1 MiB (spike 22a: 1 000 001 bytes passed, 1 100 000 did not); the
    /// contract keeps 900 000, so the broker answers with an error instead.
    static let maxReply = 900_000

    /// What Chrome sends at most, plus room for the envelope of a 60 MB pack in
    /// base64. A length beyond this is a stream that has lost its place.
    static let maxRequest = 96 * 1024 * 1024

    static func encode(_ body: Data) -> Data {
        var length = UInt32(body.count)
        var framed = Data(bytes: &length, count: 4)
        framed.append(body)
        return framed
    }
}

/// Collects the chunks of a stream and hands back whole messages.
nonisolated struct BridgeFrameReader {

    private var buffer = Data()

    /// `nil` when the length at the head of the stream is not believable: the
    /// caller should stop reading, there is no way back to a frame boundary.
    mutating func feed(_ chunk: Data) -> [Data]? {
        buffer.append(chunk)
        var messages: [Data] = []
        while buffer.count >= 4 {
            let size = buffer.prefix(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            guard Int(size) <= BridgeFrame.maxRequest else { return nil }
            guard buffer.count >= 4 + Int(size) else { break }
            messages.append(Data(buffer.dropFirst(4).prefix(Int(size))))
            buffer = Data(buffer.dropFirst(4 + Int(size)))
        }
        return messages
    }
}
