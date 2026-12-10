import SwiftUI
import BrimCore

/// The open island's tabs, icons only, at the top (your picks, 2026-09-30): Music · Timers · Calendar.
/// The row sits above the page, so it never covers the lyrics or the island's content. The highlight slides
/// to the tab you pick; hovering a tab names it.
struct TabBar: View {
    let selected: ExpandedPage
    let onSelect: (ExpandedPage) -> Void
    /// Keep-awake at the end of the row (not a tab): lit while it's on; nil hides it.
    var keepAwake: Bool?
    /// Its hover text: "Keeping your Mac awake until 15:45".
    var keepAwakeHelp = ""
    /// Opens the lengths menu (10 min … Until I stop it, Turn Off).
    var onKeepAwake: () -> Void = {}
    /// Calendar v2's narrower buttons (28 pt, was 34), on every tab while the new layout is on, so the row never jumps
    /// when you switch tabs and the Calendar's corners fit beside 4 tabs.
    var compact = false
    @Namespace private var highlight

    private var tabWidth: CGFloat { Self.tabWidth(compact: compact) }
    static func tabWidth(compact: Bool) -> CGFloat { compact ? 28 : 34 }
    static func cupWidth(compact: Bool) -> CGFloat { compact ? 28 : 30 }
    /// The whole capsule: `tabs` buttons, then the divider and the cup, 2 pt apart, 2 pt padding.
    static func width(tabs: Int, compact: Bool) -> CGFloat {
        CGFloat(tabs) * tabWidth(compact: compact) + 5 + cupWidth(compact: compact) + CGFloat(tabs + 1) * 2 + 4
    }

    /// Under a notch: the camera housing's width. The row splits around it (layout A, your pick 2026-12-10): Music and
    /// Timers left of the camera, Calendar and the coffee right of it, in the row beside the camera.
    var splitGap: CGFloat?

    var body: some View {
        if let splitGap {
            HStack(spacing: 0) {
                capsule { tab(.music, symbol: "music.note", name: "Music"); tab(.timers, symbol: "timer", name: "Timers") }
                    .frame(maxWidth: .infinity)
                Color.clear.frame(width: splitGap)
                capsule { tab(.calendar, symbol: "calendar", name: "Calendar"); cup }
                    .frame(maxWidth: .infinity)
            }
        } else {
            capsule {
                tab(.music, symbol: "music.note", name: "Music")
                tab(.timers, symbol: "timer", name: "Timers")
                tab(.calendar, symbol: "calendar", name: "Calendar")
                if keepAwake != nil {
                    Divider().frame(height: 12).padding(.horizontal, 2)
                }
                cup
            }
        }
    }

    private func capsule<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 2) { content() }
            .padding(2)
            .background(Color.primary.opacity(0.06), in: Capsule())
    }

    @ViewBuilder private var cup: some View {
        if let keepAwake {
            Button(action: onKeepAwake) {
                Image(systemName: keepAwake ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(keepAwake ? Color.orange : Color.secondary)
                    .frame(width: Self.cupWidth(compact: compact), height: 18)
                    .background(keepAwake ? Color.orange.opacity(0.2) : .clear, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(keepAwake ? keepAwakeHelp : "Keep your Mac awake…")
            .accessibilityLabel("Keep Mac awake")
            .accessibilityValue(keepAwake ? keepAwakeHelp : "Off")
        }
    }

    private func tab(_ page: ExpandedPage, symbol: String, name: String) -> some View {
        Button { onSelect(page) } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(page == selected ? (page == .timers ? Color.orange : Color.primary) : Color.secondary)
                .frame(width: tabWidth, height: 18)
                .background {
                    if page == selected {
                        Capsule()
                            .fill(Color.primary.opacity(0.14))
                            .matchedGeometryEffect(id: "selection", in: highlight)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(page == selected ? .isSelected : [])
    }
}
