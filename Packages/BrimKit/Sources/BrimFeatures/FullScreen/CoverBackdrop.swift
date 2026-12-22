import AppKit
import CoreImage
import QuartzCore
import SwiftUI

/// The full-screen player's background from the cover itself (your pick, 2026-12-14): the cover, blurred and deepened,
/// fills the screen and drifts slowly while music plays. Only the background moves: the cover in front stays still and
/// sharp, and the text and buttons stay put.
///
/// - Cheap: the blur is made once per cover, on a 96-pixel copy (blown up, it blurs further for free); the drift is a
///   Core Animation transform, drawn by the GPU at a low frame rate.
/// - Readable: darkened by how bright the cover is, plus a dark edge, so white text reads on a white or yellow cover.
/// - Paused music, paused drift: the background holds where it is. Reduce Motion: no drift at all.
/// - A new song (or a sharper cover arriving) cross-fades in 0.8 s.
struct CoverBackdrop: View {
    let artwork: NSImage?
    var playing = true
    /// Already made (the site's recordings and picture checks, which can't wait for the blur).
    var made: CoverBackdropImage.Made?

    @State private var current: CoverBackdropImage.Made?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.offscreenRender) private var offscreenRender

    var body: some View {
        let shown = made ?? current
        Group {
            if let shown {
                if offscreenRender {
                    // Pictures for checks can't draw an AppKit layer: the same image and shading, still.
                    // Filling the space it's given, never growing it.
                    Color.clear
                        .overlay {
                            Image(decorative: shown.image, scale: 1)
                                .resizable()
                                .interpolation(.medium)
                                .scaledToFill()
                        }
                        .overlay(Color.black.opacity(shown.dim))
                        .overlay(CoverBackdropImage.vignette)
                        .clipped()
                } else {
                    CoverBackdropLayers(made: shown, moving: playing && !reduceMotion)
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: artwork.map(ObjectIdentifier.init)) {
            guard made == nil else { return }
            guard let cover = artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                current = nil  // no cover: the colour gradient underneath shows
                return
            }
            let next = await Task.detached(priority: .userInitiated) { CoverBackdropImage.make(from: cover) }.value
            guard !Task.isCancelled else { return }
            current = next
        }
    }
}

nonisolated enum CoverBackdropImage {
    struct Made: Equatable, @unchecked Sendable {
        let image: CGImage
        /// How much black goes over it (0…1) so white text reads.
        let dim: Double
        /// Tells covers apart (a new song, or the sharper cover arriving) for the cross-fade.
        let id = UUID()

        static func == (a: Made, b: Made) -> Bool { a.id == b.id }
    }

    /// The width or height of the blurred copy, in pixels.
    static let side: CGFloat = 96
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// A small, blurred, richer copy of the cover, and how much to darken it.
    static func make(from cover: CGImage) -> Made? {
        let source = CIImage(cgImage: cover)
        guard source.extent.width > 0, source.extent.height > 0 else { return nil }
        let scale = side / max(source.extent.width, source.extent.height)
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let extent = small.extent.integral
        let soft = small.clampedToExtent()
            .applyingGaussianBlur(sigma: 6)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35])
            .cropped(to: extent)
        guard let image = context.createCGImage(soft, from: extent) else { return nil }
        return Made(image: image, dim: dim(forLuminance: luminance(of: soft, in: extent)))
    }

    /// Dark covers keep their colour (a fifth black); bright ones are darkened until their average is at most 0.38,
    /// where white text has over 4.5:1 contrast (WCAG AA). Never past 62%, so a white cover is grey, not black.
    static func dim(forLuminance value: Double) -> Double {
        min(0.62, max(0.2, 1 - 0.38 / max(value, 0.001)))
    }

    /// The image's average brightness, 0 (black) … 1 (white).
    static func luminance(of image: CIImage, in extent: CGRect) -> Double {
        let average = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: extent)])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])) / 255
    }

    /// The dark edge: the middle untouched, the corners deeper.
    static var vignette: some View {
        RadialGradient(colors: [.clear, .black.opacity(0.45)], center: .center, startRadius: 0, endRadius: 1400)
    }
}

private struct CoverBackdropLayers: NSViewRepresentable {
    let made: CoverBackdropImage.Made
    let moving: Bool

    func makeNSView(context: Context) -> CoverBackdropView { CoverBackdropView() }

    func updateNSView(_ view: CoverBackdropView, context: Context) {
        view.show(made)
        view.setMoving(moving)
    }
}

final class CoverBackdropView: NSView {
    /// One drift: in to 112% and a little to the side, then back, so a loop is a minute.
    static let driftSeconds: CFTimeInterval = 30
    static let reach: CGFloat = 1.12

    private let picture = CALayer()
    private let shade = CALayer()
    private let edge = CAGradientLayer()
    private var shown: UUID?
    private var moving = false
    private var laidOutSize: CGSize = .zero

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        picture.contentsGravity = .resizeAspectFill
        picture.magnificationFilter = .linear
        shade.backgroundColor = NSColor.black.cgColor
        shade.opacity = 0
        edge.type = .radial
        edge.startPoint = CGPoint(x: 0.5, y: 0.5)
        edge.endPoint = CGPoint(x: 1.05, y: 1.05)
        edge.colors = [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.45).cgColor]
        edge.locations = [0.45, 1]
        for sublayer in [picture, shade, edge] { layer?.addSublayer(sublayer) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Bigger than the screen, so the drift never shows an edge.
        picture.frame = bounds.insetBy(dx: -bounds.width * 0.06, dy: -bounds.height * 0.06)
        shade.frame = bounds
        edge.frame = bounds
        CATransaction.commit()
        restartDrift()
    }

    func show(_ made: CoverBackdropImage.Made) {
        guard made.id != shown else { return }
        let first = shown == nil
        shown = made.id
        let fade = CATransition()
        fade.type = .fade
        fade.duration = first ? 0.5 : 0.8
        picture.add(fade, forKey: "crossFade")
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.8)
        picture.contents = made.image
        shade.opacity = Float(made.dim)
        CATransaction.commit()
    }

    /// Playing: the drift runs. Paused: it holds where it is (not a jump back), and picks up from there.
    func setMoving(_ moves: Bool) {
        guard moves != moving else { return }
        moving = moves
        if picture.animation(forKey: "drift") == nil {
            restartDrift()
            return
        }
        if moves {
            let held = picture.timeOffset
            picture.speed = 1
            picture.timeOffset = 0
            picture.beginTime = 0
            picture.beginTime = picture.convertTime(CACurrentMediaTime(), from: nil) - held
        } else {
            let now = picture.convertTime(CACurrentMediaTime(), from: nil)
            picture.speed = 0
            picture.timeOffset = now
        }
    }

    private func restartDrift() {
        picture.removeAnimation(forKey: "drift")
        picture.speed = 1
        picture.timeOffset = 0
        picture.beginTime = 0
        // Starts with the music (`setMoving`): a paused song opens on a still background.
        guard bounds.width > 0, moving else { return }
        let drift = CABasicAnimation(keyPath: "transform")
        var to = CATransform3DMakeScale(Self.reach, Self.reach, 1)
        to = CATransform3DTranslate(to, -bounds.width * 0.02, bounds.height * 0.015, 0)
        drift.fromValue = CATransform3DIdentity
        drift.toValue = to
        drift.duration = Self.driftSeconds
        drift.autoreverses = true
        drift.repeatCount = .infinity
        drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        drift.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
        picture.add(drift, forKey: "drift")
    }
}
