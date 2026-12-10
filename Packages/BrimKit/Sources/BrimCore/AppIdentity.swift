import Foundation

/// Which Brim is running (2026-11-18): the one you use every day, or **Brim Dev**, the separate copy
/// `scripts/build.sh` makes for trying changes. Brim Dev keeps its own settings (its own bundle id), files and
/// Spotify sign-in, so a test build can never read, change or break yours. The normal Brim's names below are the
/// ones it has always used; they must never change, or your history, health log and sign-in would seem to vanish.
public enum AppIdentity {
    /// The normal Brim's bundle identifier (also every public release's).
    public static let normalBundleID = "com.theojones.Brim"
    /// Brim Dev's bundle identifier (`scripts/build.sh` passes it to Xcode).
    public static let devBundleID = normalBundleID + ".dev"

    public static func isDev(bundleID: String?) -> Bool { bundleID == devBundleID }

    /// True only inside Brim Dev.
    public static let isDev = isDev(bundleID: Bundle.main.bundleIdentifier)

    /// The folder in `~/Library/Application Support/` for the health log, History and Focus history.
    public static func supportFolderName(dev: Bool = isDev) -> String { dev ? "Brim Dev" : "Brim" }

    /// The reverse-DNS name for caches, lyric timing choices and the Keychain.
    public static func reverseDNS(dev: Bool = isDev) -> String { dev ? devBundleID : normalBundleID }
}
