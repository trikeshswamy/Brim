import AppKit
import SwiftUI
import Testing
@testable import BrimFeatures

/// Long lyric lines step down 15 → 13.5 → 12 pt before they're cut (your pick A, 2026-12-10). Made-up lines only.
/// Renders when BRIM_SNAPSHOTS is set, like SnapshotTests.
@MainActor
@Suite struct LyricShrinkSnapshotTests {
    @Test func renderLongLines() throws {
        guard let folder = ProcessInfo.processInfo.environment["BRIM_SNAPSHOTS"] else { return }
        let lines = [
            "A short made-up line",
            "Paper lanterns drifting slowly over the harbour while the late ferry hums",
            "Paper lanterns drifting slowly over the harbour while the late ferry hums along the dock and every window on the hill",
            "Paper lanterns drifting slowly over the harbour while the late ferry hums along the dock and every window on the hill keeps a small light burning for the ones still out at sea tonight",
        ]
        let sheet = VStack(alignment: .leading, spacing: 14) {
            ForEach(lines.indices, id: \.self) { i in
                LyricLines(current: lines[i], next: "The next made-up line")
                    .frame(width: 300, alignment: .leading)
                    .padding(8)
                    .background(Color.black)
            }
        }
        .padding(12)
        .background(Color(white: 0.15))
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try #require(renderer.nsImage)
        let tiff = try #require(image.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("lyric-shrink.png"))
    }
}
