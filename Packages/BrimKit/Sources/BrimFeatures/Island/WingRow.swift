import SwiftUI

/// The notched Notch look's wings (your pick, 2026-12-10, MacBook Air M5): 44 pt of black each side of the camera
/// housing, which has no pixels. Set by the island for resting shapes; nil everywhere else.
struct IslandWings: Equatable {
    let notch: CGFloat
    let wing: CGFloat
}

extension EnvironmentValues {
    @Entry var islandWings: IslandWings? = nil
    /// The shape grows out of a real notch (notched Notch look): the HUD uses the segmented bar.
    @Entry var islandUnderNotch = false
    /// Keep awake is on while music rests in the wings: the right wing shows its cup instead of the bars.
    @Entry var islandWingKeepAwake: KeepAwakeStore? = nil
}

/// One view in each wing, nothing under the camera: `left` centred in the left wing, `right` in the right one.
struct WingRow<Left: View, Right: View>: View {
    let wings: IslandWings
    @ViewBuilder let left: Left
    @ViewBuilder let right: Right

    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: wings.wing)
            Color.clear.frame(width: wings.notch)
            right.frame(width: wings.wing)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
