import Foundation

/// Telling browsers where `words-bridge` is.
///
/// A browser starts a native messaging host only if a permission file named
/// after it sits in the browser's `NativeMessagingHosts` folder. The file says
/// where the host is (`path`, absolute) and which extension may start it. The
/// path is the one inside this copy of Words, so it goes stale when the app is
/// moved: `refresh` mends the files that are already there.
///
/// Foundation only, and every location is passed in, so the checks can point it
/// at a folder of their own.
nonisolated enum BrowserConnection {

    static let hostName = "com.words.bridge"
    static let filename = "com.words.bridge.json"

    /// Words EX. The id is fixed by the key in its manifest.
    static let allowedOrigin = "chrome-extension://lmnfdianmjjpnibeccgjmfamhmhgeedj/"

    struct Browser: Identifiable, Hashable, Sendable {
        var name: String
        /// The browser's own data folder, relative to Application Support.
        /// Not a sign the browser is installed: other tools make these folders
        /// for browsers that never were; the app is looked for by `bundleID`.
        var dataFolder: String
        /// The app, to find it wherever it is installed and show its icon.
        var bundleID: String

        var id: String { name }

        func hostsFolder(in support: URL) -> URL {
            support.appending(path: dataFolder, directoryHint: .isDirectory)
                .appending(path: "NativeMessagingHosts", directoryHint: .isDirectory)
        }

        func permissionFile(in support: URL) -> URL {
            hostsFolder(in: support).appending(path: BrowserConnection.filename)
        }
    }

    /// Chromium browsers, which start a native messaging host the way Chrome
    /// does, each from its own folder. Chrome and Dia were confirmed on the
    /// author's Mac; the others follow each browser's documented folder
    /// (DECISIONS п. 188).
    static let known: [Browser] = [
        Browser(name: "Chrome", dataFolder: "Google/Chrome", bundleID: "com.google.Chrome"), // not UI: browser names and folders
        Browser(name: "Dia", dataFolder: "Dia/User Data", bundleID: "company.thebrowser.dia"), // not UI: browser names and folders
        Browser(name: "Arc", dataFolder: "Arc/User Data", bundleID: "company.thebrowser.Browser"), // not UI: browser names and folders
        Browser(name: "Brave", dataFolder: "BraveSoftware/Brave-Browser", bundleID: "com.brave.Browser"), // not UI: browser names and folders
        Browser(name: "Microsoft Edge", dataFolder: "Microsoft Edge", bundleID: "com.microsoft.edgemac"), // not UI: browser names and folders
        Browser(name: "Vivaldi", dataFolder: "Vivaldi", bundleID: "com.vivaldi.Vivaldi"), // not UI: browser names and folders
        Browser(name: "Chromium", dataFolder: "Chromium", bundleID: "org.chromium.Chromium"), // not UI: browser names and folders
    ]

    /// Browsers Words EX cannot run in yet: shown, greyed, so that the learner
    /// knows why theirs is not offered.
    struct OtherBrowser: Identifiable, Hashable, Sendable {
        var name: String
        var bundleID: String
        var id: String { bundleID }
    }

    static let unsupported: [OtherBrowser] = [
        OtherBrowser(name: "Safari", bundleID: "com.apple.Safari"), // not UI: browser names
        OtherBrowser(name: "Firefox", bundleID: "org.mozilla.firefox"), // not UI: browser names
        OtherBrowser(name: "Opera", bundleID: "com.operasoftware.Opera"), // not UI: browser names
        OtherBrowser(name: "Orion", bundleID: "com.kagi.kagimacOS"), // not UI: browser names
        OtherBrowser(name: "Zen", bundleID: "app.zen-browser.zen"), // not UI: browser names
    ]

    /// Where Words EX is installed from: its page in the Chrome Web Store
    /// (DECISIONS п. 232).
    static let storeURL = URL(string: "https://chromewebstore.google.com/detail/words-ex/lmnfdianmjjpnibeccgjmfamhmhgeedj")! // not UI: a link

    static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Application Support", directoryHint: .isDirectory) // not UI: browser names and folders
    }

    /// Where the bridge is in the running app.
    static func bridgeURL(in bundle: Bundle = .main) -> URL {
        bundle.bundleURL.appending(path: "Contents/MacOS/words-bridge")
    }

    // MARK: - The file

    private static func permissionObject(bridgePath: String) -> [String: Any] {
        [
            "name": hostName,
            "description": "Words ↔ Words EX", // not UI: the native messaging host's description
            "path": bridgePath,
            "type": "stdio",
            "allowed_origins": [allowedOrigin],
        ]
    }

    static func permissionFile(bridgePath: String) -> Data {
        let object = permissionObject(bridgePath: bridgePath)
        return (try? JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// What a browser's file says about this copy of Words.
    enum State: Equatable, Sendable {
        case notConnected
        case connected
        /// A file is there but points somewhere else (Words moved) or is not
        /// ours to read.
        case outOfDate(path: String?)
    }

    static func state(of browser: Browser, bridge: URL, in support: URL = applicationSupport) -> State {
        let file = browser.permissionFile(in: support)
        guard let data = try? Data(contentsOf: file) else { return .notConnected }
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        // By content, not by bytes: a file written by Scripts/install-bridge.sh
        // (same fields, other formatting) is as good as the app's own.
        if let object, NSDictionary(dictionary: object).isEqual(to: permissionObject(bridgePath: bridge.path)) {
            return .connected
        }
        return .outOfDate(path: object?["path"] as? String)
    }

    /// Whether any browser can start this copy of Words' bridge.
    static func isAnyConnected(bridge: URL, in support: URL = applicationSupport) -> Bool {
        known.contains { state(of: $0, bridge: bridge, in: support) == .connected }
    }

    // MARK: - Connecting

    enum Failure: Error, Equatable {
        case noBridge
        case write(browser: String, reason: String)
    }

    /// Writes the file into each browser's folder, creating `NativeMessagingHosts`
    /// (Chrome does not make it until something needs it). Returns the files.
    @discardableResult
    static func connect(_ browsers: [Browser], bridge: URL, in support: URL = applicationSupport) throws -> [URL] {
        guard FileManager.default.isExecutableFile(atPath: bridge.path) else { throw Failure.noBridge }
        var written: [URL] = []
        for browser in browsers {
            do {
                try FileManager.default.createDirectory(at: browser.hostsFolder(in: support), withIntermediateDirectories: true)
                let file = browser.permissionFile(in: support)
                try permissionFile(bridgePath: bridge.path).write(to: file, options: .atomic)
                written.append(file)
            } catch {
                throw Failure.write(browser: browser.name, reason: error.localizedDescription)
            }
        }
        return written
    }

    /// Takes the file away. The folder stays: it is the browser's, and other
    /// hosts may be in it.
    static func disconnect(_ browsers: [Browser], in support: URL = applicationSupport) {
        for browser in browsers {
            try? FileManager.default.removeItem(at: browser.permissionFile(in: support))
        }
    }

    /// At launch: where a file has been put and it no longer matches this copy
    /// of Words, write it again. Never connects a browser that was not
    /// connected; the learner did that, or did not.
    @discardableResult
    static func refresh(bridge: URL, in support: URL = applicationSupport) -> [Browser] {
        guard FileManager.default.isExecutableFile(atPath: bridge.path) else { return [] }
        let stale = known.filter {
            if case .outOfDate = state(of: $0, bridge: bridge, in: support) { return true }
            return false
        }
        return stale.filter { (try? connect([$0], bridge: bridge, in: support)) != nil }
    }
}
