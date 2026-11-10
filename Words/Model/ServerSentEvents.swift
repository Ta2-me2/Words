import Foundation

/// One event of a server-sent stream.
nonisolated struct SSEEvent: Equatable, Sendable {
    /// The `event:` name; `nil` for a plain message.
    var event: String?
    var data: String
}

/// Reads a server-sent event stream (WHATWG) from bytes as they arrive, in
/// pieces of any size — down to one byte.
///
/// Works on bytes and decodes a line only once it is whole, so a character
/// that two pieces split between them is not broken.
nonisolated struct SSEParser: Sendable {

    private var line: [UInt8] = []
    /// The last byte was `\r`: a `\n` right after it belongs to the same line end.
    private var pendingCR = false
    private var bytesSeen = 0
    private var data: [String] = []
    private var eventName: String?

    init() {}

    mutating func feed(_ bytes: some Sequence<UInt8>) -> [SSEEvent] {
        var events: [SSEEvent] = []
        for byte in bytes {
            if pendingCR {
                pendingCR = false
                if byte == 0x0A { continue }
            }
            switch byte {
            case 0x0A:
                finishLine(into: &events)
            case 0x0D:
                pendingCR = true
                finishLine(into: &events)
            default:
                line.append(byte)
                // The byte order mark may only open the stream.
                if bytesSeen < 3, line == [0xEF, 0xBB, 0xBF] { line.removeAll() }
            }
            bytesSeen += 1
        }
        return events
    }

    /// The stream ended. An event without its closing blank line is dropped,
    /// as the format says.
    mutating func finish() -> [SSEEvent] {
        line.removeAll()
        data.removeAll()
        eventName = nil
        pendingCR = false
        return []
    }

    private mutating func finishLine(into events: inout [SSEEvent]) {
        defer { line.removeAll(keepingCapacity: true) }

        if line.isEmpty {
            if !data.isEmpty {
                events.append(SSEEvent(event: eventName, data: data.joined(separator: "\n")))
            }
            data.removeAll()
            eventName = nil
            return
        }
        // A comment, such as the keep-alive some gateways send.
        if line.first == 0x3A { return }

        let text = String(decoding: line, as: UTF8.self)
        let field: String
        var value: String
        if let colon = text.firstIndex(of: ":") {
            field = String(text[..<colon])
            value = String(text[text.index(after: colon)...])
            if value.hasPrefix(" ") { value.removeFirst() }
        } else {
            field = text
            value = ""
        }
        switch field {
        case "data": data.append(value)
        case "event": eventName = value
        default: break
        }
    }
}
