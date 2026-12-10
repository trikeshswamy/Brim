import SwiftUI

/// Notices v2 (your mockup OK, 2026-11-26): one look for charging and earbuds in the 320 × 48 notice. The symbol, what
/// happened in grey over the detail in white, and a ring with the level inside on the right.
struct TwoLineNotice: View {
    let symbol: String
    var symbolTint: Color = .primary
    let caption: String
    let detail: String
    var ring: NoticeRing?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(symbolTint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(caption)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 6)
            if let ring { ring }
        }
        // The ring sits 11 pt from the right, so it's centred in the 24 pt corner (48 tall) and clear of it.
        .padding(.leading, 16)
        .padding(.trailing, 11)
        .accessibilityElement(children: .combine)
    }
}

/// The level in a ring (your earbuds pick, 2026-11-25): 26 pt, a 2.5 pt line, the number inside with clear space
/// round it (you rejected the number touching the circle).
struct NoticeRing: View {
    let level: Int
    var tint: Color = .primary

    var body: some View {
        let fraction = CGFloat(min(max(level, 0), 100)) / 100
        ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(level)")
                .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
        }
        .frame(width: 26, height: 26)
        .accessibilityLabel("\(level) percent")
    }

    /// Earbuds and battery alike: yellow under 20%, red at 10% and under (your earbuds picks, 2026-11-25).
    static func tint(for level: Int, normal: Color = .primary) -> Color {
        level <= 10 ? .red : level < 20 ? .yellow : normal
    }

    /// Earbuds (your pick, 2026-11-27): green at 80% and over, white from 50, yellow under 50, red at 10% and under.
    static func earbudsTint(for level: Int) -> Color {
        level <= 10 ? .red : level < 50 ? .yellow : level >= 80 ? .green : .primary
    }
}
