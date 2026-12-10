import Testing
@testable import BrimCore

/// Beta updates (2026-11-18): off means normal versions only, as before; on adds the `beta` tag.
struct UpdateChannelsTests {
    @Test func offAllowsNoTags() {
        #expect(UpdateChannels.allowed(betaOn: false).isEmpty)
    }

    @Test func onAllowsBetaOnly() {
        #expect(UpdateChannels.allowed(betaOn: true) == ["beta"])
    }

    @Test func theNamesMatchTheReleaseScript() {
        // scripts/release.sh --beta passes `--channel beta`; Settings stores the switch under this key.
        #expect(UpdateChannels.beta == "beta")
        #expect(UpdateChannels.betaKey == "updates.beta")
    }
}
