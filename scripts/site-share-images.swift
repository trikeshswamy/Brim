// Draws the website's share images into public/site:
//   og.png (1200×630): the card iMessage, X, WhatsApp and LinkedIn show for a shared link.
//   apple-touch-icon.png (180×180): the icon for a page saved to an iPhone's home screen.
// Run from the repo root: swift scripts/site-share-images.swift
// Uses only AppKit (this Mac has no image tools). Colours come from home.css's dark ("Work") tokens.
import AppKit

let site = URL(fileURLWithPath: "public/site")

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}
let bg = rgb(0x12110f), ink = rgb(0xefe7da), soft = rgb(0xa39a8c), amber = rgb(0xe9a25b), slate = rgb(0x8fa3c4)

// Draws into a bitmap with a top-left origin (like the web page), then writes a PNG.
func png(_ w: Int, _ h: Int, to name: String, _ draw: (CGContext) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let cg = g.cgContext
    cg.translateBy(x: 0, y: CGFloat(h)); cg.scaleBy(x: 1, y: -1)
    draw(cg)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: site.appendingPathComponent(name))
    print("wrote public/site/\(name) (\(w)×\(h))")
}

func serif(_ size: CGFloat, italic: Bool = false) -> NSFont {
    var d = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)!
    if italic { d = d.withSymbolicTraits(.italic) }
    return NSFont(descriptor: d, size: size)!
}

// Text drawn in the flipped context: NSString draws upside down unless the context is flipped for AppKit too.
func text(_ s: NSAttributedString, at p: CGPoint, in cg: CGContext) {
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    s.draw(at: p)
}

// ---------- og.png ----------
png(1200, 630, to: "og.png") { cg in
    cg.setFillColor(bg.cgColor); cg.fill(CGRect(x: 0, y: 0, width: 1200, height: 630))

    // The site's dithered dots (4×4 Bayer), a low sun at the bottom right, amber near it and slate further out.
    let bayer: [CGFloat] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
    let pitch: CGFloat = 6, dot: CGFloat = 3
    for row in 0..<Int(630 / pitch) {
        for col in 0..<Int(1200 / pitch) {
            let x = CGFloat(col) * pitch, y = CGFloat(row) * pitch
            let nx = x / 1200, ny = y / 630
            let dx = nx - 0.92, dy = (ny - 1.12) * 1.25
            let v = max(0, 1 - sqrt(dx * dx + dy * dy) / 0.78) * min(1, max(0, (nx - 0.6) / 0.2))
            guard v > (bayer[(row % 4) * 4 + col % 4] + 0.5) / 16 else { continue }
            let warm = v > 0.45
            cg.setFillColor((warm ? amber : slate).withAlphaComponent(warm ? 0.9 : 0.55).cgColor)
            cg.fill(CGRect(x: x, y: y, width: dot, height: dot))
        }
    }

    // Wordmark.
    cg.setFillColor(amber.cgColor); cg.fillEllipse(in: CGRect(x: 72, y: 78, width: 14, height: 14))
    text(NSAttributedString(string: "Brim", attributes: [.font: serif(38), .foregroundColor: ink]), at: CGPoint(x: 98, y: 62), in: cg)

    // Headline, with "notch." in amber italic like the page.
    let h = serif(66)
    let lines: [[(String, Bool)]] = [[("Your music and", false)], [("your next call,", false)], [("in the ", false), ("notch.", true)]]
    for (i, line) in lines.enumerated() {
        let s = NSMutableAttributedString()
        for (part, accent) in line {
            s.append(NSAttributedString(string: part, attributes: [
                .font: accent ? serif(66, italic: true) : h, .foregroundColor: accent ? amber : ink, .kern: -1.4]))
        }
        text(s, at: CGPoint(x: 70, y: 168 + CGFloat(i) * 80), in: cg)
    }
    text(NSAttributedString(string: "Free and open source  ·  macOS 26  ·  Apple Silicon MacBooks",
                            attributes: [.font: NSFont.systemFont(ofSize: 24), .foregroundColor: soft]),
         at: CGPoint(x: 72, y: 456), in: cg)

    // A real capture of Brim's island showing lyrics, as a card on the right.
    let shot = NSImage(contentsOf: site.appendingPathComponent("media/gen/notch/lyrics.jpg"))!
    var r = CGRect(origin: .zero, size: shot.size)
    let cgShot = shot.cgImage(forProposedRect: &r, context: nil, hints: nil)!
    let crop = cgShot.cropping(to: CGRect(x: 120, y: 36, width: 1160, height: 600))!
    let card = CGRect(x: 676, y: 150, width: 464, height: 240)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: NSColor.black.withAlphaComponent(0.6).cgColor)
    cg.setFillColor(NSColor.black.cgColor)
    cg.addPath(CGPath(roundedRect: card, cornerWidth: 22, cornerHeight: 22, transform: nil)); cg.fillPath()
    cg.restoreGState()
    cg.saveGState()
    cg.addPath(CGPath(roundedRect: card, cornerWidth: 22, cornerHeight: 22, transform: nil)); cg.clip()
    // The bitmap draws bottom-up in the flipped context, so flip it back locally.
    cg.translateBy(x: card.minX, y: card.maxY); cg.scaleBy(x: 1, y: -1)
    cg.draw(crop, in: CGRect(origin: .zero, size: card.size))
    cg.restoreGState()
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.12).cgColor); cg.setLineWidth(1)
    cg.addPath(CGPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 22, cornerHeight: 22, transform: nil)); cg.strokePath()
}

// ---------- apple-touch-icon.png: logo.svg's shapes, full bleed (iOS rounds the corners itself) ----------
png(180, 180, to: "apple-touch-icon.png") { cg in
    let k: CGFloat = 180 / 256
    cg.scaleBy(x: k, y: k)
    let room = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [rgb(0x3a2717).cgColor, rgb(0x140e0a).cgColor, rgb(0x050404).cgColor] as CFArray,
                          locations: [0, 0.5, 1])!
    cg.drawRadialGradient(room, startCenter: CGPoint(x: 128, y: 256), startRadius: 0,
                          endCenter: CGPoint(x: 128, y: 256), endRadius: 269, options: [.drawsAfterEndLocation])
    let isl = CGMutablePath()
    isl.move(to: CGPoint(x: 52, y: -2)); isl.addLine(to: CGPoint(x: 204, y: -2)); isl.addLine(to: CGPoint(x: 204, y: 70))
    isl.addArc(tangent1End: CGPoint(x: 204, y: 116), tangent2End: CGPoint(x: 158, y: 116), radius: 46)
    isl.addLine(to: CGPoint(x: 98, y: 116))
    isl.addArc(tangent1End: CGPoint(x: 52, y: 116), tangent2End: CGPoint(x: 52, y: 70), radius: 46)
    isl.closeSubpath()
    cg.setFillColor(NSColor.black.cgColor); cg.addPath(isl); cg.fillPath()
    cg.setFillColor(rgb(0xffb35c).cgColor)
    cg.fillEllipse(in: CGRect(x: 94, y: 47, width: 28, height: 38))
    cg.fillEllipse(in: CGRect(x: 134, y: 47, width: 28, height: 38))
}
