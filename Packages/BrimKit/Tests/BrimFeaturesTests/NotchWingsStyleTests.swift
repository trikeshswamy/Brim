import Testing
@testable import BrimCore
@testable import BrimFeatures

/// Your screenshot (2026-12-10): with "Slim line" chosen on the M1, the M5's notch showed a 16 pt line in one wing.
@MainActor
@Suite struct NotchWingsStyleTests {
    @Test func slimIdleSleepsInTheWings() {
        let island = IslandCoordinator()
        island.setIdleStyle(.slimLine)
        #expect(island.surface == .slim)
        island.setNotchWings(true)
        #expect(island.surface == .compact(.resting))
        island.setNotchWings(false)  // a display without a notch: your slim line again
        #expect(island.surface == .slim)
    }

    @Test func otherStylesAreLeftAlone() {
        let island = IslandCoordinator()
        island.setNotchWings(true)
        island.setIdleStyle(.hidden)
        #expect(island.surface == .hidden)
    }
}
