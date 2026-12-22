import SwiftUI

/// Album art with rounded corners, or a quiet placeholder while it loads or when there is none.
struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat
    /// Width × height when not square (`CoverFit`: a video still kept wide, a small one not stretched).
    var frame: CGSize?
    /// The placeholder's symbol: a note for music, a film frame for a video with no picture.
    var placeholder = "music.note"

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)  // a small still blown up: smooth, not blocky
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(.quaternary)
                Image(systemName: placeholder)
                    .font(.system(size: min(frame?.height ?? size, size) * 0.42, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: frame?.width ?? size, height: frame?.height ?? size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}
