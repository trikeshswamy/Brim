import Testing
@testable import BrimCore

/// Brim Dev (2026-11-18): its own folders and sign-in; the normal Brim's names must never change, or your history,
/// health log, lyric timings and Spotify sign-in would seem to vanish after an update.
struct AppIdentityTests {
    @Test func theNormalBrimKeepsItsNames() {
        #expect(AppIdentity.supportFolderName(dev: false) == "Brim")
        #expect(AppIdentity.reverseDNS(dev: false) == "com.theojones.Brim")
        #expect(AppIdentity.normalBundleID == "com.theojones.Brim")
    }

    @Test func brimDevHasItsOwn() {
        #expect(AppIdentity.supportFolderName(dev: true) == "Brim Dev")
        #expect(AppIdentity.reverseDNS(dev: true) == "com.theojones.Brim.dev")
    }

    @Test func onlyTheDevBundleIDCountsAsDev() {
        #expect(AppIdentity.isDev(bundleID: "com.theojones.Brim.dev"))
        #expect(!AppIdentity.isDev(bundleID: "com.theojones.Brim"))
        #expect(!AppIdentity.isDev(bundleID: "com.theojones.Brim.development"))
        #expect(!AppIdentity.isDev(bundleID: nil))
    }

    @Test func testsRunAsTheNormalBrim() {
        // The test runner isn't Brim Dev, so the stores' default paths here are the normal ones.
        #expect(!AppIdentity.isDev)
    }
}
