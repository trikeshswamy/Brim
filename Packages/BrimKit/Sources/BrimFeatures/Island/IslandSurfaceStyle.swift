import SwiftUI
import BrimCore

/// The island's background for the chosen appearance (Settings → Island → Appearance).
/// - Liquid Glass: a floating rounded shape (`BrimGlass` picks the right glass for the macOS version).
/// - Black: a notch hanging from the top edge, with white content whatever the system look.
struct IslandSurfaceStyle: ViewModifier {
    let appearance: IslandAppearance
    let cornerRadius: CGFloat
    let shoulder: CGFloat
    /// Black only: 0 hangs from the edge (flat top); half the height floats as a capsule (the HUD).
    var topRadius: CGFloat = 0
    /// Black only: a notice's soft rim in its colour (your pick, 2026-12-10), and which notice it is, so each new one pulses.
    var glow: (color: Color, key: String)?

    func body(content: Content) -> some View {
        switch appearance {
        case .liquidGlass:
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .clipShape(shape)  // the HUD's fill must follow the island's corners
                .brimGlass(in: shape)
                .contentShape(shape)
        case .blackPill:
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .environment(\.colorScheme, .dark)
                .background(Color.black, in: shape)
                .clipShape(shape)
                .contentShape(shape)
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)  // floats like the glass does
        case .black:
            let shape = NotchShape(bottomRadius: cornerRadius, shoulder: shoulder, topRadius: topRadius)
            content
                .environment(\.colorScheme, .dark)
                .padding(.horizontal, shoulder)  // the shoulders sit outside the island's width
                .background(Color.black, in: shape)
                .clipShape(shape)
                .contentShape(shape)
                .background {
                    if let glow { NoticeGlow(shape: shape, color: glow.color).id(glow.key) }
                }
        }
    }
}

extension View {
    func islandSurface(_ appearance: IslandAppearance, for surface: IslandSurface,
                       geometry: IslandDisplayGeometry = .reference) -> some View {
        modifier(IslandSurfaceStyle(
            appearance: appearance,
            cornerRadius: IslandMetrics.cornerRadius(for: surface, appearance: appearance, geometry: geometry),
            shoulder: IslandMetrics.notchShoulder(for: surface, appearance: appearance, geometry: geometry),
            topRadius: IslandMetrics.notchTopRadius(for: surface, appearance: appearance, geometry: geometry),
            glow: NoticeGlow.color(for: surface).map { ($0, String(describing: surface)) }
        ))
    }
}

/// A notice's soft rim around the notch (your pick, 2026-12-10, after the glow on macOS's HUD): it brightens once as the
/// notice arrives (0.35 s), then settles to a faint glow until the notice folds back. Reduce Motion: just the faint glow.
struct NoticeGlow: View {
    let shape: NotchShape
    let color: Color
    @State private var lit = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        shape
            .stroke(color, lineWidth: 3)
            .blur(radius: 6)
            .opacity(lit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                guard !reduceMotion else { return lit = 0.4 }
                withAnimation(.easeOut(duration: 0.35)) { lit = 1 }
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.easeInOut(duration: 0.9)) { lit = 0.4 }
            }
    }

    /// Red for an event, orange for timers, Claude's clay for Claude, white for headphones, green for power.
    static func color(for surface: IslandSurface) -> Color? {
        switch surface {
        case .compact(.calendar): .red
        case .compact(.timerNotice), .compact(.timerDone): .orange
        case .compact(.claude): Color(red: 0.85, green: 0.47, blue: 0.34)
        case .compact(.headphones): .white
        case .compact(.battery): .green
        default: nil
        }
    }
}

/// The notch on newer MacBooks: flat against the top edge, rounded bottom corners, and small inward
/// curves ("shoulders") where it meets the edge, so it looks like part of the screen's frame.
/// Both values animate, so the notch grows smoothly between the slim line, the pill, and the open island.
nonisolated struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var shoulder: CGFloat
    /// Above 0 the notch lets go of the edge: rounded top corners, no shoulders (the Black HUD floats).
    var topRadius: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(bottomRadius, shoulder), topRadius) }
        set {
            bottomRadius = newValue.first.first
            shoulder = newValue.first.second
            topRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        // Letting go of the edge: the shoulders give way to round top corners as the shape drops down.
        if topRadius > 0.5 {
            let body = rect.insetBy(dx: min(shoulder, rect.width / 4), dy: 0)
            let top = min(topRadius, body.height / 2, body.width / 2)
            let bottom = min(bottomRadius, body.height / 2, body.width / 2)
            return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                          bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
                .path(in: body)
        }
        // Smooth like Apple's own corners (your ask, 2026-12-10): every bend eases in and out instead of a circle's
        // sudden turn. Each curve starts further back along the edge (1.3 × the radius for the bottom corners,
        // 1.25 × the width for the shoulders) and bends hardest in the middle.
        let s = min(shoulder, rect.width / 4, rect.height / 3)
        let drop = min(s * 1.25, rect.height / 3)                       // how far down a shoulder reaches
        let r = max(0, min(bottomRadius, (rect.width - 2 * s) / 2, rect.height - drop))
        let e = min(r * 1.3, (rect.width - 2 * s) / 2, rect.height - drop)  // how far a bottom corner reaches
        let k: CGFloat = 0.72  // handle length: 0.55 would be a circle
        let left = rect.minX + s
        let right = rect.maxX - s
        let top = rect.minY
        let bottom = rect.maxY
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: top))
        if s > 0 {
            path.addCurve(to: CGPoint(x: left, y: top + drop),
                          control1: CGPoint(x: rect.minX + k * s, y: top),
                          control2: CGPoint(x: left, y: top + (1 - k) * drop))
        }
        path.addLine(to: CGPoint(x: left, y: bottom - e))
        path.addCurve(to: CGPoint(x: left + e, y: bottom),
                      control1: CGPoint(x: left, y: bottom - (1 - k) * e),
                      control2: CGPoint(x: left + (1 - k) * e, y: bottom))
        path.addLine(to: CGPoint(x: right - e, y: bottom))
        path.addCurve(to: CGPoint(x: right, y: bottom - e),
                      control1: CGPoint(x: right - (1 - k) * e, y: bottom),
                      control2: CGPoint(x: right, y: bottom - (1 - k) * e))
        path.addLine(to: CGPoint(x: right, y: top + drop))
        if s > 0 {
            path.addCurve(to: CGPoint(x: rect.maxX, y: top),
                          control1: CGPoint(x: right, y: top + (1 - k) * drop),
                          control2: CGPoint(x: rect.maxX - k * s, y: top))
        }
        path.closeSubpath()
        return path
    }
}
