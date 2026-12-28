import Foundation
import Testing
@testable import AppUpdates

struct AvailableUpdateTests {

    private func emptyDefaults() -> UserDefaults {
        let name = "AppUpdatesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func newerIsDecidedByNumberNotByText() {
        let ten = AvailableUpdate(build: "10", version: "2.1.0")
        #expect(ten.isNewer(than: "9"))
        #expect(!ten.isNewer(than: "10"))
        #expect(!ten.isNewer(than: "11"))
        #expect(AvailableUpdate(build: "1.0.10", version: "1.0.10").isNewer(than: "1.0.9"))
    }

    @Test func anOfferSurvivesQuitting() {
        let defaults = emptyDefaults()
        let update = AvailableUpdate(build: "5", version: "2.1.0")
        AvailableUpdate.remember(update, in: defaults)
        #expect(AvailableUpdate.remembered(in: defaults, runningBuild: "4") == update)
    }

    @Test func anInstalledOfferIsForgotten() {
        let defaults = emptyDefaults()
        AvailableUpdate.remember(AvailableUpdate(build: "5", version: "2.1.0"), in: defaults)
        #expect(AvailableUpdate.remembered(in: defaults, runningBuild: "5") == nil)
        #expect(defaults.object(forKey: AvailableUpdate.key) == nil)
    }

    @Test func aSkippedOfferIsForgotten() {
        let defaults = emptyDefaults()
        AvailableUpdate.remember(AvailableUpdate(build: "5", version: "2.1.0"), in: defaults)
        AvailableUpdate.remember(nil, in: defaults)
        #expect(AvailableUpdate.remembered(in: defaults, runningBuild: "4") == nil)
    }

    @Test func somethingElseUnderTheKeyIsNotAnOffer() {
        let defaults = emptyDefaults()
        defaults.set("2.1.0", forKey: AvailableUpdate.key)
        #expect(AvailableUpdate.remembered(in: defaults, runningBuild: "4") == nil)
    }
}
