import Foundation

/// Beta updates (2026-11-18): Settings → About → Get beta updates. Brim's one update feed lists normal versions and,
/// tagged `beta`, versions being tried first. Sparkle shows a tagged version only to a Brim that allows its tag, so
/// with the switch off (the default) nothing changes: you get normal versions only, exactly as before.
public enum UpdateChannels {
    /// The UserDefaults key behind the switch.
    public static let betaKey = "updates.beta"
    /// The tag `scripts/release.sh --beta` gives a version in the feed.
    public static let beta = "beta"

    /// The tags this Brim accepts besides normal versions.
    public static func allowed(betaOn: Bool) -> Set<String> { betaOn ? [beta] : [] }
}
