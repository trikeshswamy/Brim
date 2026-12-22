import AppKit
import SwiftUI
import Testing
@testable import BrimFeatures

/// The full-screen player's blurred-cover background (your pick, 2026-12-14).
struct CoverBackdropTests {
    /// A cover of one colour, `pixels` wide, with a band of a second colour (so the blur has something to soften).
    static func cover(_ color: NSColor, band: NSColor = .systemTeal, pixels: Int = 600, wide: Bool = false) -> CGImage {
        let width = wide ? pixels * 16 / 9 : pixels
        let context = CGContext(data: nil, width: width, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: pixels))
        context.setFillColor(band.cgColor)
        context.fillEllipse(in: CGRect(x: width / 2, y: pixels / 5, width: width / 3, height: pixels / 2))
        return context.makeImage()!
    }

    /// Dark covers keep their colour (a fifth black); bright ones darken until white text reads; never past 62%.
    @Test func brighterCoversAreDarkenedMore() {
        #expect(CoverBackdropImage.dim(forLuminance: 0.05) == 0.2)
        #expect(abs(CoverBackdropImage.dim(forLuminance: 0.5) - 0.24) < 0.001)
        #expect(CoverBackdropImage.dim(forLuminance: 1) == 0.62)
    }

    /// The blur is made once, on a copy at most 96 pixels on its longer side (a video's still keeps its shape).
    @Test func theBlurIsMadeOnASmallCopy() throws {
        let square = try #require(CoverBackdropImage.make(from: Self.cover(.systemRed)))
        #expect(max(square.image.width, square.image.height) == 96)
        let video = try #require(CoverBackdropImage.make(from: Self.cover(.systemRed, wide: true)))
        #expect(video.image.width == 96 && (54...55).contains(video.image.height))   // 16:9, rounded out to whole pixels
    }

    @Test func aWhiteCoverIsDarkenedAndADarkOneKeepsItsColour() throws {
        let white = try #require(CoverBackdropImage.make(from: Self.cover(.white, band: .white)))
        #expect(white.dim > 0.6)   // about the 62% limit
        let dark = try #require(CoverBackdropImage.make(from: Self.cover(NSColor(white: 0.08, alpha: 1), band: .black)))
        #expect(dark.dim == 0.2)
    }
}

/// `BRIM_SNAPSHOTS=<folder>`: cover-backdrop.png, the background for a colourful and a white cover.
@MainActor
struct CoverBackdropSnapshot {
    nonisolated private static let folder = ProcessInfo.processInfo.environment["BRIM_SNAPSHOTS"]

    @Test(.enabled(if: folder != nil)) func render() throws {
        let out = URL(fileURLWithPath: try #require(Self.folder))
        for (name, color, band) in [("cover-backdrop.png", NSColor.systemOrange, NSColor.systemIndigo),
                                    ("cover-backdrop-white.png", NSColor.white, NSColor.systemYellow)] {
            let cover = CoverBackdropTests.cover(color, band: band)
            let made = try #require(CoverBackdropImage.make(from: cover))
            let view = ZStack(alignment: .topLeading) {
                CoverBackdrop(artwork: nil, made: made)
                HStack(alignment: .top, spacing: 40) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(decorative: cover, scale: 1).resizable().frame(width: 280, height: 280)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text("Song title").font(.system(size: 22, weight: .bold))
                        Text("Artist").font(.system(size: 18)).opacity(0.7)
                    }
                    VStack(alignment: .leading, spacing: 18) {
                        Text("A lyric line being sung").font(.system(size: 30, weight: .bold))
                        Text("the next line").font(.system(size: 30, weight: .bold)).opacity(0.45)
                    }
                    .padding(.top, 60)
                }
                .foregroundStyle(.white)
                .padding(60)
            }
            .frame(width: 1100, height: 520)
            .environment(\.offscreenRender, true)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let tiff = try #require(renderer.nsImage?.tiffRepresentation)
            let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
            try png.write(to: out.appendingPathComponent(name))
        }
    }
}
