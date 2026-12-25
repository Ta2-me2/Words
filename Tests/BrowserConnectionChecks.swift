import Foundation

// The permission files that let browsers start the bridge: what they say,
// where they go, and mending them when Words has moved.

func checkBrowserConnection() {
    section("Connecting browsers")

    let root = FileManager.default.temporaryDirectory.appending(path: "connection-checks-\(UUID().uuidString)")
    let support = root.appending(path: "Application Support")
    defer { try? FileManager.default.removeItem(at: root) }
    func makeBridge(_ name: String) -> URL {
        let folder = root.appending(path: name).appending(path: "Words.app/Contents/MacOS")
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tool = folder.appending(path: "words-bridge")
        try! Data("#!/bin/sh\n".utf8).write(to: tool)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return tool
    }
    let chrome = BrowserConnection.known[0]
    let dia = BrowserConnection.known[1]
    func json(_ browser: BrowserConnection.Browser) -> [String: Any]? {
        (try? Data(contentsOf: browser.permissionFile(in: support)))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    // MARK: The file
    let body = (try? JSONSerialization.jsonObject(with: BrowserConnection.permissionFile(bridgePath: "/A B/words-bridge"))) as? [String: Any]
    check("the file names the host, the path, stdio and Words EX",
          body?["name"] as? String == "com.words.bridge"
              && body?["path"] as? String == "/A B/words-bridge"
              && body?["type"] as? String == "stdio"
              && body?["allowed_origins"] as? [String] == ["chrome-extension://lmnfdianmjjpnibeccgjmfamhmhgeedj/"])
    check("the same path gives the same bytes",
          BrowserConnection.permissionFile(bridgePath: "/x") == BrowserConnection.permissionFile(bridgePath: "/x"))

    // MARK: Where
    check("Chrome's folder", chrome.hostsFolder(in: support).path.hasSuffix("Application Support/Google/Chrome/NativeMessagingHosts"))
    check("Dia's folder", dia.hostsFolder(in: support).path.hasSuffix("Application Support/Dia/User Data/NativeMessagingHosts"))
    check("every browser has its own folder and app id",
          Set(BrowserConnection.known.map(\.dataFolder)).count == BrowserConnection.known.count
              && Set((BrowserConnection.known.map(\.bundleID) + BrowserConnection.unsupported.map(\.bundleID))).count
                  == BrowserConnection.known.count + BrowserConnection.unsupported.count)
    check("Chrome and Dia lead the list", chrome.name == "Chrome" && dia.name == "Dia")
    check("Edge's and Brave's folders",
          BrowserConnection.known.first { $0.name == "Microsoft Edge" }?.hostsFolder(in: support).path
              .hasSuffix("Application Support/Microsoft Edge/NativeMessagingHosts") == true
              && BrowserConnection.known.first { $0.name == "Brave" }?.hostsFolder(in: support).path
              .hasSuffix("Application Support/BraveSoftware/Brave-Browser/NativeMessagingHosts") == true)
    check("Safari and Firefox are shown as not supported, never connected",
          BrowserConnection.unsupported.map(\.name).contains("Safari")
              && !BrowserConnection.known.map(\.name).contains("Safari")
              && BrowserConnection.unsupported.map(\.name).contains("Firefox"))
    check("the store link opens the extension the bridge answers",
          BrowserConnection.storeURL.host() == "chromewebstore.google.com"
              && BrowserConnection.allowedOrigin == "chrome-extension://\(BrowserConnection.storeURL.lastPathComponent)/")
    try! FileManager.default.createDirectory(at: support.appending(path: "Dia/User Data"), withIntermediateDirectories: true)

    // MARK: Connecting
    let first = makeBridge("first")
    check("a bridge that is not there cannot be connected",
          (try? BrowserConnection.connect([dia], bridge: root.appending(path: "nowhere"), in: support)) == nil)
    check("nothing connected yet", BrowserConnection.state(of: dia, bridge: first, in: support) == .notConnected)

    let written = try? BrowserConnection.connect([dia], bridge: first, in: support)
    check("connect writes the file, making NativeMessagingHosts", written == [dia.permissionFile(in: support)] && json(dia)?["path"] as? String == first.path)
    check("the browser is then connected", BrowserConnection.state(of: dia, bridge: first, in: support) == .connected)
    check("a browser not asked for is left alone", BrowserConnection.state(of: chrome, bridge: first, in: support) == .notConnected)

    // MARK: Moving
    let second = makeBridge("second")
    check("after a move the file is out of date, and says where it points",
          BrowserConnection.state(of: dia, bridge: second, in: support) == .outOfDate(path: first.path))
    let mended = BrowserConnection.refresh(bridge: second, in: support)
    check("refresh mends the file that was there", mended == [dia] && json(dia)?["path"] as? String == second.path)
    check("refresh does not connect a browser that was not", !FileManager.default.fileExists(atPath: chrome.permissionFile(in: support).path))
    check("a second refresh finds nothing to do", BrowserConnection.refresh(bridge: second, in: support).isEmpty)

    let gone = root.appending(path: "gone")
    check("refresh with no bridge at the path does nothing", BrowserConnection.refresh(bridge: gone, in: support).isEmpty && json(dia)?["path"] as? String == second.path)

    try! Data("not json".utf8).write(to: dia.permissionFile(in: support))
    check("a file nobody can read is out of date, and mended",
          BrowserConnection.state(of: dia, bridge: second, in: support) == .outOfDate(path: nil)
              && BrowserConnection.refresh(bridge: second, in: support) == [dia]
              && BrowserConnection.state(of: dia, bridge: second, in: support) == .connected)

    // The shell script writes the same fields by hand, with a trailing newline.
    let handWritten = """
    {
      "allowed_origins" : ["\(BrowserConnection.allowedOrigin)"],
      "description" : "Words ↔ Words EX",
      "name" : "\(BrowserConnection.hostName)",
      "path" : "\(second.path)",
      "type" : "stdio"
    }

    """
    try! Data(handWritten.utf8).write(to: dia.permissionFile(in: support))
    check("a file with the same fields and other formatting is connected (A-032)",
          BrowserConnection.state(of: dia, bridge: second, in: support) == .connected
              && BrowserConnection.refresh(bridge: second, in: support).isEmpty)
    check("the same formatting with another path is still out of date",
          BrowserConnection.state(of: dia, bridge: first, in: support) == .outOfDate(path: second.path))

    // MARK: Disconnecting
    let other = dia.hostsFolder(in: support).appending(path: "com.other.host.json")
    try! Data("{}".utf8).write(to: other)
    BrowserConnection.disconnect([dia, chrome], in: support)
    check("disconnect removes our file and nothing else",
          BrowserConnection.state(of: dia, bridge: second, in: support) == .notConnected
              && FileManager.default.fileExists(atPath: other.path))
}
