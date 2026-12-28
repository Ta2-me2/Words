import Foundation
import Sparkle

/// A newer version somebody has been told about and has not installed yet.
///
/// Kept in the app's defaults. Sparkle asks for the feed once a day, so without
/// this an app that was quit with the button on screen would open without it
/// and only offer the update again tomorrow.
public struct AvailableUpdate: Equatable, Sendable {

    /// `CFBundleVersion`: what decides which of two versions is newer.
    public let build: String
    /// `CFBundleShortVersionString`: what a person reads.
    public let version: String

    public init(build: String, version: String) {
        self.build = build
        self.version = version
    }

    /// Whether this is newer than the copy that is running. The comparison is
    /// Sparkle's own, so that the button and the installer never disagree:
    /// as text, "10" would come before "9".
    public func isNewer(than runningBuild: String) -> Bool {
        SUStandardVersionComparator.default.compareVersion(runningBuild, toVersion: build) == .orderedAscending
    }

    // MARK: - Between launches

    static let key = "AppUpdates.available"

    /// What was on offer when the app was last open, unless this copy has
    /// caught up with it since — by the button or by hand.
    static func remembered(in defaults: UserDefaults, runningBuild: String) -> AvailableUpdate? {
        guard let stored = defaults.dictionary(forKey: key) as? [String: String],
              let build = stored["build"], let version = stored["version"] else { return nil }
        let update = AvailableUpdate(build: build, version: version)
        guard update.isNewer(than: runningBuild) else {
            defaults.removeObject(forKey: key)
            return nil
        }
        return update
    }

    static func remember(_ update: AvailableUpdate?, in defaults: UserDefaults) {
        if let update {
            defaults.set(["build": update.build, "version": update.version], forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
