import AppKit
import Observation
import OSLog
import Sparkle

/// Keeps an app distributed on GitHub Releases up to date.
///
/// Sparkle does the work: once a day it reads the feed attached to the latest
/// release, and on a press it downloads the new version, checks its signature,
/// replaces the app and opens it again. This class only changes how the news
/// arrives: nothing pops up over what somebody is doing. `available` is set, the
/// app shows a button, and Sparkle's window opens when the button is pressed.
///
/// Where the feed is and which key signs it are in Info.plist (`SUFeedURL`,
/// `SUPublicEDKey`).
@MainActor
@Observable
public final class AppUpdater {

    /// The newer version on offer. The button is on screen while there is one.
    public private(set) var available: AvailableUpdate?

    /// The update was asked for and could not be put in place. The page of the
    /// release is then the way to do it by hand.
    public private(set) var installFailed = false

    /// False for the moments when a check is already under way.
    public private(set) var canCheck = false

    /// Whether to look for a new version once a day.
    public var checksAutomatically: Bool {
        didSet {
            guard oldValue != checksAutomatically else { return }
            controller.updater.automaticallyChecksForUpdates = checksAutomatically
        }
    }

    /// The page of the latest release, for updating by hand.
    public let releasePage: URL

    @ObservationIgnored private let controller: SPUStandardUpdaterController
    @ObservationIgnored private let listener: Listener
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observation: NSKeyValueObservation?
    @ObservationIgnored private var isStarted = false
    /// From "Install Update" until it is installed or has failed: only then is
    /// an error about the update rather than about a check with no network.
    @ObservationIgnored private var isInstalling = false

    private static let log = Logger(subsystem: "AppUpdates", category: "updater")

    /// - Parameter repository: `owner/name` on GitHub.
    public init(repository: String, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        releasePage = URL(string: "https://github.com/\(repository)/releases/latest")!
        listener = Listener()
        controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: listener, userDriverDelegate: listener)
        checksAutomatically = controller.updater.automaticallyChecksForUpdates
        let build = Bundle.main.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as? String ?? "0"
        available = AvailableUpdate.remembered(in: defaults, runningBuild: build)
        listener.owner = self
    }

    /// Begins the daily checks. Call it once there is a window to show the
    /// button in; calling it again does nothing.
    public func start() {
        guard !isStarted else { return }
        do {
            try controller.updater.start()
            isStarted = true
        } catch {
            // A build without a key or a feed: it runs, it just cannot update.
            Self.log.error("not started: \(error.localizedDescription, privacy: .public)")
            return
        }
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            MainActor.assumeIsolated { self?.canCheck = updater.canCheckForUpdates }
        }
    }

    /// The button and the menu item: shows what is new and offers to install
    /// it, or says that this version is the latest.
    public func checkForUpdates() {
        installFailed = false
        controller.checkForUpdates(nil)
    }

    // MARK: - What Sparkle says

    fileprivate func found(_ update: AvailableUpdate) {
        available = update
        AvailableUpdate.remember(update, in: defaults)
    }

    fileprivate func foundNothing() {
        available = nil
        AvailableUpdate.remember(nil, in: defaults)
    }

    fileprivate func chose(_ choice: SPUUserUpdateChoice) {
        isInstalling = choice == .install
        // "Skip This Version" takes the button away until the next version.
        // "Remind Me Later" leaves it where it is.
        if choice == .skip { foundNothing() }
    }

    fileprivate func finished(with error: (any Error)?) {
        defer { isInstalling = false }
        guard isInstalling, let error = error as NSError? else { return }
        let code = SUError(rawValue: OSStatus(truncatingIfNeeded: error.code))
        guard error.domain != SUSparkleErrorDomain
                || (code != .installationCanceledError && code != .installationAuthorizeLaterError) else { return }
        Self.log.error("not installed: \(error.localizedDescription, privacy: .public)")
        installFailed = true
    }
}

/// Sparkle's delegate protocols are Objective-C's, and an `@Observable` class
/// is better off without being an `NSObject`.
@MainActor
private final class Listener: NSObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {

    weak var owner: AppUpdater?

    // MARK: SPUUpdaterDelegate

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        owner?.found(AvailableUpdate(build: item.versionString, version: item.displayVersionString))
    }

    /// The latest already, or the newest one is skipped or needs a newer macOS:
    /// either way there is nothing to put on a button.
    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        owner?.foundNothing()
    }

    func updater(
        _ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
        forUpdate updateItem: SUAppcastItem, state: SPUUserUpdateState
    ) {
        owner?.chose(choice)
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        owner?.finished(with: error)
    }

    // MARK: SPUStandardUserDriverDelegate

    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Never by itself: the button says it, and the press opens the window.
    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        false
    }
}
