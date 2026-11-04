import Darwin
import Foundation

// words-bridge: the native messaging host that Words EX talks to.
//
// Chrome starts it, writes framed JSON requests to its stdin and reads framed
// answers from its stdout. Nothing else may be written to stdout, so anything
// to say goes to stderr. It exits when the browser closes the pipe.

setvbuf(stdout, nil, _IOFBF, 0)

// The version of the Words this tool sits in: Contents/MacOS/words-bridge, and
// Contents/Info.plist two steps up.
let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
let info = NSDictionary(contentsOf: executable.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Info.plist"))
let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"

let handler = BridgeHandler(folder: LibraryLocation.folder, wordsVersion: version)
var reader = BridgeFrameReader()
var chunk = [UInt8](repeating: 0, count: 64 * 1024)

while true {
    let count = read(STDIN_FILENO, &chunk, chunk.count)
    if count <= 0 { break }
    guard let messages = reader.feed(Data(chunk[0 ..< count])) else {
        FileHandle.standardError.write(Data("words-bridge: lost the frame boundary, exiting\n".utf8))
        exit(1)
    }
    for message in messages {
        let framed = BridgeFrame.encode(handler.respond(to: message))
        framed.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let wrote = write(STDOUT_FILENO, buffer.baseAddress! + offset, buffer.count - offset)
                if wrote <= 0 { exit(0) }
                offset += wrote
            }
        }
    }
}
