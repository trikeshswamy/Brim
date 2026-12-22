import AppKit

/// An app's own colour, for the edge bar of a player that's playing (your pick A, 2026-12-11): Spotify green, IINA
/// blue, Dia yellow. Read from the app's icon once and kept: the average of its strongly coloured pixels on a 32 × 32
/// copy. Icons with no real colour (black, grey, white) give none, and the bar stays white.
enum AppTone {
    private static var cache: [String: NSColor?] = [:]

    static func of(bundleID: String?) -> NSColor? {
        guard let bundleID else { return nil }
        if let known = cache[bundleID] { return known }
        let tone = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .flatMap { tone(of: NSWorkspace.shared.icon(forFile: $0.path)) }
        cache[bundleID] = tone
        return tone
    }

    /// Never darker than 60% brightness, so a deep colour still shows on the black island.
    nonisolated static func tone(of icon: NSImage) -> NSColor? {
        let side = 32
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        var red = 0.0, green = 0.0, blue = 0.0, count = 0.0
        for x in 0..<side {
            for y in 0..<side {
                guard let pixel = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), pixel.alphaComponent > 0.9,
                      pixel.saturationComponent > 0.45, pixel.brightnessComponent > 0.35 else { continue }
                red += pixel.redComponent; green += pixel.greenComponent; blue += pixel.blueComponent; count += 1
            }
        }
        guard count >= 8 else { return nil }
        let average = NSColor(srgbRed: red / count, green: green / count, blue: blue / count, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return NSColor(hue: hue, saturation: saturation, brightness: max(brightness, 0.6), alpha: 1)
    }
}
