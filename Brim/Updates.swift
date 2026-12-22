import AppKit
import BrimCore
import os
import Sparkle

/// In-app updates with Sparkle (your go, 2026-10-29): once a day Brim reads the appcast on the public repo's latest
/// release; a new version is shown and installed only if you say so, and only if its EdDSA signature matches the key
/// in Info.plist. Debug builds never update themselves (a release would replace build/Brim.app or Brim Dev).
///
/// Beta updates (2026-11-18): the same feed also lists versions tagged `beta`; `UpdateChannelsDelegate` lets Sparkle
/// see them only when Settings → About → Get beta updates is on. Off (the default) behaves exactly as before.
@MainActor
final class Updates {
    private let controller: SPUStandardUpdaterController
    /// Sparkle keeps only a weak reference to its delegate, so Brim holds it.
    private let delegate = UpdateChannelsDelegate()

    init() {
        // Off in debug builds and in your daily Brim (DAILY, set by scripts/install-daily.sh, your pick 2026-12-11):
        // that one updates from this repo, never from the public download.
        #if DEBUG || DAILY
        let start = false
        #else
        let start = true
        #endif
        controller = SPUStandardUpdaterController(startingUpdater: start, updaterDelegate: delegate,
                                                  userDriverDelegate: nil)
    }

    /// Settings → About → Check for Updates…
    func check() {
        #if DEBUG || DAILY
        let alert = NSAlert()
        alert.messageText = "Updates are off in this build"
        alert.informativeText = "It updates with scripts/install-daily.sh. The public Brim checks for updates once a day."
        alert.runModal()
        #else
        controller.checkForUpdates(nil)
        #endif
    }
}

/// Which tagged versions Sparkle may offer, read fresh at every check, and one log line per check's outcome
/// (version numbers and error codes only), so a broken feed shows up in Brim's log instead of staying silent.
@MainActor
final class UpdateChannelsDelegate: NSObject, SPUUpdaterDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        UpdateChannels.allowed(betaOn: UserDefaults.standard.bool(forKey: UpdateChannels.betaKey))
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        Log.app.notice("Updates: found \(item.displayVersionString, privacy: .public) (\(item.channel ?? "normal", privacy: .public))")
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        let reason = (error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? Int
        Log.app.notice("Updates: none newer (reason \(reason ?? -1, privacy: .public))")
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        let error = error as NSError
        // Sparkle also ends a check that found nothing this way; that one is already logged above.
        if error.domain == SUSparkleErrorDomain, error.code == Int(SUError.noUpdateError.rawValue) { return }
        Log.app.error("Updates: check stopped (\(error.domain, privacy: .public) \(error.code, privacy: .public))")
    }
}
