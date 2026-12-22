import AppKit
import LaunchStationCore
import SwiftUI

/// Everything needed to draw one app's icon from a pack. Part of the cache key, so a change redraws it.
struct PackArt: Hashable {
    enum Source: Hashable {
        /// A finished image, and possibly another for the dark style.
        case image(URL, dark: URL?)
        /// A glyph file on a background.
        case recipe(URL, IconPack.Icon)
        /// The app's own icon, reshaped to match.
        case restyle
    }
    var source: Source
    var style: IconPack.Style
    /// Changes when packs are reloaded, because a file may have changed under the same name.
    var revision: Int
}

/// Draws icons from packs with Core Graphics. Called on background threads.
enum PackRenderer {
    /// Apple's icon grid: artwork fills 824 of 1024 points, and the rest is room for the shadow.
    private static let inset = 100.0 / 1024
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Draws an icon, or returns nil if the pack's file can't be drawn. `original` supplies the app's own icon.
    static func render(_ art: PackArt, look: IconLook, pixels: Int, original: (_ dark: Bool) -> CGImage?) -> CGImage? {
        switch art.source {
        case .restyle:
            guard look.kind == .color, let icon = original(look.dark) else { return nil }
            return restyled(icon, style: art.style, pixels: pixels)
        case .image(let url, let dark):
            let file = look.dark && look.kind == .color ? dark ?? url : url
            guard let image = load(file, pixels: pixels) else { return nil }
            switch look.kind {
            case .color: return image
            case .clear: return monochrome(image) { ($0, $0, $0, 0.35 + 0.6 * $0) }
            case .tinted(let hue, let saturation, let brightness): return tint(image, hue, saturation, brightness, dark: look.dark)
            }
        case .recipe(let glyph, let icon):
            switch look.kind {
            case .color:
                let colors = palette(icon, style: art.style, dark: look.dark)
                return draw(glyph: glyph, icon: icon, colors: colors, style: art.style, pixels: pixels)
            case .clear:
                let mask = draw(glyph: glyph, icon: icon, colors: ([.black], .white), style: .flat, pixels: pixels, shadow: false)
                return mask.flatMap { IconProvider.glass($0, dark: look.dark) }
            case .tinted(let hue, let saturation, let brightness):
                let mask = draw(glyph: glyph, icon: icon, colors: ([.black], .white), style: .flat, pixels: pixels, shadow: false)
                return mask.flatMap { tint($0, hue, saturation, brightness, dark: look.dark) }
            }
        }
    }

    // MARK: Colors

    /// The background gradient and glyph color. The dark style moves the color from the background to the glyph.
    static func palette(_ icon: IconPack.Icon, style: IconPack.Style, dark: Bool) -> ([PackColor], PackColor) {
        let background = icon.background.compactMap(PackColor.init(hex:)), glyph = PackColor(hex: icon.color) ?? .white
        guard dark else { return (background, glyph) }
        if style == .skeuomorphic {
            // A dark glyph would vanish into the darkened background.
            return (background.map { $0.mixed(with: .black, 0.62) }, (glyph.luminance < 0.4 ? .white : glyph).mixed(with: .black, 0.08))
        }
        let tile = [PackColor(hex: "#313135")!, PackColor(hex: "#1B1B1D")!]
        // A glyph with a color of its own keeps it. Otherwise it takes the background's, or white if that is gray.
        let accent = background.max { saturation($0) < saturation($1) } ?? .white
        var color = saturation(glyph) > 0.3 ? glyph : saturation(accent) < 0.34 ? .white : accent
        while color.luminance < 0.42 { color = color.mixed(with: .white, 0.18) }
        return (tile, color)
    }

    private static func saturation(_ color: PackColor) -> Double {
        let high = max(color.red, color.green, color.blue), low = min(color.red, color.green, color.blue)
        return high == 0 ? 0 : (high - low) / high
    }

    private static func cg(_ color: PackColor, _ alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }

    // MARK: Drawing

    private static func canvas(_ pixels: Int) -> CGContext? {
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .high
        return context
    }

    /// The tile within the canvas.
    private static func tile(_ pixels: Int) -> CGRect {
        CGRect(x: 0, y: 0, width: pixels, height: pixels).insetBy(dx: Double(pixels) * inset, dy: Double(pixels) * inset)
    }

    /// The outline of an icon: a rounded square, a little tighter than the one in macOS 26.
    private static func outline(_ rect: CGRect) -> CGPath {
        RoundedRectangle(cornerRadius: rect.width * 0.225, style: .continuous).path(in: rect).cgPath
    }

    private static func gradient(_ context: CGContext, _ colors: [CGColor], from top: CGFloat, to bottom: CGFloat) {
        let all = colors.count == 1 ? colors + colors : colors
        guard let gradient = CGGradient(colorsSpace: space, colors: all as CFArray, locations: nil) else { return }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Runs drawing code clipped to a path, without affecting what comes after.
    private static func clipped(_ context: CGContext, to path: CGPath, _ draw: () -> Void) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        draw()
        context.restoreGState()
    }

    private static func draw(glyph url: URL, icon: IconPack.Icon, colors: ([PackColor], PackColor), style: IconPack.Style, pixels: Int, shadow: Bool = true) -> CGImage? {
        guard let context = canvas(pixels) else { return nil }
        let rect = tile(pixels), shape = outline(rect), size = rect.width
        guard let glyph = drawing(url, color: colors.1, background: colors.0[colors.0.count / 2], pixels: Int(size.rounded())) else { return nil }
        if style == .flat {
            if shadow { dropShadow(context, shape, size: size, soft: true) }
            clipped(context, to: shape) {
                gradient(context, colors.0.map { cg($0) }, from: rect.maxY, to: rect.minY)
                context.draw(glyph, in: rect)
            }
            return context.makeImage()
        }

        dropShadow(context, shape, size: size, soft: false)
        clipped(context, to: shape) {
            gradient(context, colors.0.map { cg($0) }, from: rect.maxY, to: rect.minY)
            texture(context, icon.material, in: rect)
            if let object = solid(glyph) {
                context.saveGState()
                context.setShadow(offset: CGSize(width: 0, height: -size * 0.016), blur: size * 0.03, color: CGColor(gray: 0, alpha: 0.6))
                context.draw(object, in: rect)
                context.restoreGState()
            }
        }
        finish(context, icon.material, shape, rect)
        return context.makeImage()
    }

    /// The app's own icon in a pack's shape. Drawn a little large, so the glass edge macOS adds is cut off.
    private static func restyled(_ icon: CGImage, style: IconPack.Style, pixels: Int) -> CGImage? {
        guard let context = canvas(pixels) else { return nil }
        let rect = tile(pixels), shape = outline(rect), full = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        dropShadow(context, shape, size: rect.width, soft: style == .flat)
        clipped(context, to: shape) {
            context.setFillColor(gray: 0.5, alpha: 1)
            context.fill(rect)
            context.draw(icon, in: full.insetBy(dx: -full.width * 0.026, dy: -full.width * 0.026))
        }
        if style == .skeuomorphic { finish(context, .gloss, shape, rect) }
        return context.makeImage()
    }

    private static func dropShadow(_ context: CGContext, _ shape: CGPath, size: CGFloat, soft: Bool) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -size * (soft ? 0.01 : 0.018)), blur: size * (soft ? 0.025 : 0.045), color: CGColor(gray: 0, alpha: soft ? 0.3 : 0.6))
        context.addPath(shape)
        context.setFillColor(gray: 0, alpha: 1)
        context.fillPath()
        context.restoreGState()
    }

    // MARK: Skeuomorphic

    /// Makes a flat glyph look like an object: lit from above, with a bright upper edge and a dark lower one.
    private static func solid(_ glyph: CGImage) -> CGImage? {
        let pixels = glyph.width
        guard let context = canvas(pixels) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: pixels, height: pixels), step = max(1, CGFloat(pixels) * 0.007)
        context.draw(glyph, in: rect)
        context.setBlendMode(.sourceAtop)
        gradient(context, [CGColor(gray: 1, alpha: 0.28), CGColor(gray: 1, alpha: 0), CGColor(gray: 0, alpha: 0.22)], from: rect.maxY * 0.85, to: rect.maxY * 0.15)
        /// The part of the glyph that a copy moved up or down doesn't cover.
        func edge(_ offset: CGFloat, gray: CGFloat) -> CGImage? {
            guard let layer = canvas(pixels) else { return nil }
            layer.draw(glyph, in: rect)
            layer.setBlendMode(.sourceIn)
            layer.setFillColor(gray: gray, alpha: 1)
            layer.fill(rect)
            layer.setBlendMode(.destinationOut)
            layer.draw(glyph, in: rect.offsetBy(dx: 0, dy: offset))
            return layer.makeImage()
        }
        for (offset, gray, alpha) in [(-step, 1.0, 0.75), (step, 0.0, 0.35)] {
            guard let image = edge(offset, gray: gray) else { continue }
            context.setAlpha(alpha)
            context.draw(image, in: rect)
        }
        return context.makeImage()
    }

    /// Lays a material over the background color.
    private static func texture(_ context: CGContext, _ material: IconPack.Material, in rect: CGRect) {
        context.saveGState()
        defer { context.restoreGState() }
        if let grain = Texture.image(material) {
            context.setBlendMode(material == .linen ? .softLight : .overlay)
            context.setAlpha(material == .paper ? 0.35 : 0.9)
            context.draw(grain, in: rect)
        }
        context.setAlpha(1)
        context.setBlendMode(.normal)
        // Light falls from above, so every surface darkens toward the bottom and the sides.
        gradient(context, [CGColor(gray: 1, alpha: 0.2), CGColor(gray: 1, alpha: 0), CGColor(gray: 0, alpha: 0.24)], from: rect.maxY, to: rect.minY)
        guard material != .paper, let vignette = CGGradient(colorsSpace: space, colors: [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.24)] as CFArray, locations: [0.6, 1]) else { return }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        context.drawRadialGradient(vignette, startCenter: center, startRadius: 0, endCenter: center, endRadius: rect.width * 0.68, options: .drawsAfterEndLocation)
    }

    /// The shine and the beveled rim, drawn last because they lie on top of everything.
    private static func finish(_ context: CGContext, _ material: IconPack.Material, _ shape: CGPath, _ rect: CGRect) {
        let size = rect.width
        clipped(context, to: shape) {
            if material == .gloss || material == .glass {
                // The curved reflection of early iPhone icons.
                let bubble = CGPath(ellipseIn: CGRect(x: rect.midX - size * 0.95, y: rect.minY + size * 0.5, width: size * 1.9, height: size * 1.2), transform: nil)
                clipped(context, to: bubble) {
                    gradient(context, [CGColor(gray: 1, alpha: material == .gloss ? 0.46 : 0.32), CGColor(gray: 1, alpha: 0.07)], from: rect.maxY, to: rect.minY + size * 0.5)
                }
            }
            // Strokes are twice as wide as they look, since the outer half is clipped away.
            context.setLineWidth(size * 0.022)
            context.addPath(shape)
            context.replacePathWithStrokedPath()
            context.clip()
            gradient(context, [CGColor(gray: 1, alpha: 0.75), CGColor(gray: 1, alpha: 0.12), CGColor(gray: 0, alpha: 0.4)], from: rect.maxY, to: rect.minY)
        }
        context.saveGState()
        context.addPath(shape)
        context.setLineWidth(max(1, size * 0.004))
        context.setStrokeColor(gray: 0, alpha: 0.45)
        context.strokePath()
        context.restoreGState()
    }

    // MARK: Files

    /// An SVG glyph with the pack's colors filled in.
    static func drawing(_ url: URL, color: PackColor, background: PackColor, pixels: Int) -> CGImage? {
        guard var text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        text = text.replacingOccurrences(of: "currentColor", with: color.hex).replacingOccurrences(of: "var(--background)", with: background.hex)
        return NSImage(data: Data(text.utf8)).flatMap { flatten($0, pixels: pixels) }
    }

    /// A pack's own image. Bitmaps are scaled while decoding, so a huge one can't fill the memory.
    private static func load(_ url: URL, pixels: Int) -> CGImage? {
        if url.pathExtension.lowercased() == "svg" {
            return NSImage(contentsOf: url).flatMap { flatten($0, pixels: pixels) }
        }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let context = canvas(pixels) else { return nil }
        // Fitted, so an image that isn't square isn't stretched.
        let scale = CGFloat(pixels) / CGFloat(max(image.width, image.height)), size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        context.draw(image, in: CGRect(x: (CGFloat(pixels) - size.width) / 2, y: (CGFloat(pixels) - size.height) / 2, width: size.width, height: size.height))
        return context.makeImage()
    }

    private static func flatten(_ image: NSImage, pixels: Int) -> CGImage? {
        guard image.isValid, image.size.width > 0, let context = canvas(pixels) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return context.makeImage()
    }

    // MARK: Clear and tinted

    /// Rebuilds each pixel from its brightness. The closure returns red, green, blue and opacity.
    private static func monochrome(_ image: CGImage, _ color: (Double) -> (Double, Double, Double, Double)) -> CGImage? {
        guard let context = canvas(image.width), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.width))
        let table = (0...255).map { color(Double($0) / 255) }
        let bytes = data.bindMemory(to: UInt8.self, capacity: image.width * image.width * 4)
        for i in stride(from: 0, to: image.width * image.width * 4, by: 4) where bytes[i + 3] > 0 {
            let alpha = Double(bytes[i + 3]) / 255
            let light = (0.3 * Double(bytes[i]) + 0.59 * Double(bytes[i + 1]) + 0.11 * Double(bytes[i + 2])) / alpha
            let (red, green, blue, opacity) = table[Int(min(255, light))]
            let a = alpha * opacity * 255
            bytes[i] = UInt8(red * a); bytes[i + 1] = UInt8(green * a); bytes[i + 2] = UInt8(blue * a); bytes[i + 3] = UInt8(a)
        }
        return context.makeImage()
    }

    private static func tint(_ image: CGImage, _ hue: Double, _ saturation: Double, _ brightness: Double, dark: Bool) -> CGImage? {
        let color = NSColor(colorSpace: .sRGB, hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
        let base = PackColor(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
        return monochrome(image) { light in
            let out = dark ? PackColor(hex: "#1B1B1D")!.mixed(with: base, light) : base.mixed(with: .white, light)
            return (out.red, out.green, out.blue, 1)
        }
    }
}

/// Surfaces for skeuomorphic icons, drawn from noise the first time they are needed.
private enum Texture {
    static func image(_ material: IconPack.Material) -> CGImage? {
        switch material {
        case .gloss, .glass: nil
        case .metal: metal
        case .paper: paper
        case .leather: leather
        case .wood: wood
        case .linen: LinenBackground.weave
        }
    }

    private static let side = 384
    /// Brushed sideways.
    private static let metal = make { x, y in 0.5 + 0.13 * noise(Double(x) / 90, Double(y) * 0.9, 1) + 0.05 * noise(Double(x) / 14, Double(y), 2) }
    private static let paper = make { x, y in 0.5 + 0.2 * noise(Double(x) / 1.6, Double(y) / 1.6, 3) + 0.12 * noise(Double(x) / 9, Double(y) / 9, 4) }
    /// Rounded grains with dark creases between them.
    private static let leather = make { x, y in
        let grain = abs(noise(Double(x) / 7, Double(y) / 7, 5)) + 0.5 * abs(noise(Double(x) / 3.5, Double(y) / 3.5, 6))
        return 0.34 + min(0.24, grain * 0.42) + 0.06 * noise(Double(x) / 60, Double(y) / 60, 7)
    }
    /// Rings of a trunk cut lengthwise.
    private static let wood = make { x, y in
        let bend = noise(Double(x) / 150, Double(y) / 46, 8) * 3.2
        return 0.48 + 0.12 * sin((Double(y) / 13 + bend) * 2) + 0.09 * noise(Double(x) / 50, Double(y) / 1.5, 9)
    }

    private static func make(_ value: (Int, Int) -> Double) -> CGImage? {
        var bytes = [UInt8](repeating: 0, count: side * side)
        for y in 0..<side { for x in 0..<side { bytes[y * side + x] = UInt8((value(x, y) * 255).clamped(0...255)) } }
        return CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                         space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage()
    }

    /// Smooth noise from -1 to 1. The seed gives each layer its own pattern.
    private static func noise(_ x: Double, _ y: Double, _ seed: Int) -> Double {
        let (left, top) = (Int(x.rounded(.down)), Int(y.rounded(.down)))
        func corner(_ x: Int, _ y: Int) -> Double {
            var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263 &+ seed &* 1_274_126_177))
            h = (h ^ (h >> 13)) &* 0xBF58_476D_1CE4_E5B9
            return Double((h ^ (h >> 29)) & 0xFFFF) / 32767.5 - 1
        }
        func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        let (u, v) = (ease(x - Double(left)), ease(y - Double(top)))
        let upper = corner(left, top) * (1 - u) + corner(left + 1, top) * u
        let lower = corner(left, top + 1) * (1 - u) + corner(left + 1, top + 1) * u
        return upper * (1 - v) + lower * v
    }
}
