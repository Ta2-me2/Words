# AppUpdates

An "Update" button for a Mac app that is distributed on GitHub Releases.

[Sparkle](https://sparkle-project.org) reads the feed attached to the latest release once a day, and on a press downloads the new version, checks its signature, replaces the app and opens it again. This package turns Sparkle's pop-up into state for a button of the app's own: `AppUpdater.available` is set while there is a newer version, and nothing opens until `checkForUpdates()` is called.

The package knows nothing about the app it is in. To use it elsewhere, copy the folder, then:

1. **Info.plist**: `SUFeedURL` (`https://github.com/OWNER/REPO/releases/latest/download/appcast.xml`), `SUPublicEDKey` (from Sparkle's `generate_keys`), `SUEnableAutomaticChecks`, `SUVerifyUpdateBeforeExtraction`, `SURequireSignedFeed` and `SURequireFeedBundleIdentifier` = YES, `SUAllowsAutomaticUpdates` = NO. `Config/Words-Info.plist` is an example.
2. **Code**: keep one `AppUpdater(repository: "OWNER/REPO")`, call `start()` once a window is up, show a button while `available` is not `nil`, and a link to `releasePage` when `installFailed`. `Words/Features/Updates/UpdateButton.swift` is an example.
3. **Every release**: raise `CFBundleVersion`, run `Scripts/make-appcast.sh APP.dmg NOTES.md OWNER/REPO`, and attach the image and `appcast.xml` to a release whose tag is the version exactly. To swap only the image of the published version, with the same app in it, run the script with `REPLACE_IMAGE=1`.

The private key lives in the author's Keychain. Without a paid Apple certificate it cannot be rotated: lose it, and installed copies never update again.

Tests: `swift test --package-path Packages/AppUpdates`.
