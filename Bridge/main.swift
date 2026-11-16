import AppKit
import Darwin
import Foundation

// words-bridge: the native messaging host that Words EX talks to.
//
// Chrome starts it, writes framed JSON requests to its stdin and reads framed
// answers from its stdout. Nothing else may be written to stdout, so anything
// to say goes to stderr. It exits when the browser closes the pipe.
//
// The commands of version 1 are answered here (`BridgeHandler`). `ai.*` goes
// to Words over its socket, and Words is started without a window for
// `ai.ask` when nobody listens (`BridgeRelay`).

setvbuf(stdout, nil, _IOFBF, 0)

// The Words this tool sits in: Contents/MacOS/words-bridge, and Contents/Info.plist
// two steps up.
let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
let appURL = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let info = NSDictionary(contentsOf: appURL.appending(path: "Contents/Info.plist"))
let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"

let handler = BridgeHandler(folder: LibraryLocation.folder, wordsVersion: version)

/// Starts Words without a window. A Words that is already open is found by
/// its bundle id and left as it is; it listens on the socket itself.
func launchWords() throws {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.hides = true
    configuration.addsToRecentItems = false
    configuration.createsNewApplicationInstance = false
    configuration.arguments = ["--bridge-host"]
    if let folder = ProcessInfo.processInfo.environment[LibraryLocation.folderVariable] {
        configuration.environment = [LibraryLocation.folderVariable: folder]
    }
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var failure: Error?
    NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
        failure = error
        done.signal()
    }
    done.wait()
    if let failure { throw failure }
}

let wake = BridgeWake(
    connect: { BridgeSocket.connect(to: $0) },
    launch: launchWords,
    pause: { Thread.sleep(forTimeInterval: $0) },
    now: { Date() }
)

let relay = BridgeRelay(
    socketPath: BridgeSocket.path(in: LibraryLocation.folder),
    wake: wake,
    handle: { handler.respond(to: $0) },
    output: { body in
        // The browser went away: nobody is left to answer.
        if !BridgeSocket.write(BridgeFrame.encode(body), to: STDOUT_FILENO) { exit(0) }
    }
)

var reader = BridgeFrameReader()
var chunk = [UInt8](repeating: 0, count: 64 * 1024)

while true {
    let count = read(STDIN_FILENO, &chunk, chunk.count)
    if count <= 0 { break }
    guard let messages = reader.feed(Data(chunk[0 ..< count])) else {
        FileHandle.standardError.write(Data("words-bridge: lost the frame boundary, exiting\n".utf8))
        exit(1)
    }
    for message in messages { relay.receive(message) }
}
relay.close()
