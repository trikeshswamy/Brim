import Testing
@testable import BrimSystem

/// How Brim spots a page's video when its player shows no buttons (2026-12-16: a private window on a Flowplayer site
/// showed Accessibility only an AXGroup called "video playback").
struct SafariMediaElementTests {
    @Test func videoAndAudioElementsCount() {
        #expect(SafariAccessibilityMedia.isMediaElement("video playback"))
        #expect(SafariAccessibilityMedia.isMediaElement("Audio Playback"))
    }

    @Test func otherGroupsDoNot() {
        #expect(!SafariAccessibilityMedia.isMediaElement(nil))
        #expect(!SafariAccessibilityMedia.isMediaElement("group"))
        #expect(!SafariAccessibilityMedia.isMediaElement("content information"))
    }
}
