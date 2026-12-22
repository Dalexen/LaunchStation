import AppKit
import CoreImage
import IconBridge
import LaunchStationCore

/// How an icon is drawn, once "automatic" is settled.
struct IconLook: Hashable {
    /// What happens to the artwork's colors.
    enum Kind: Hashable { case color, clear, tinted(hue: Double, saturation: Double, brightness: Double) }
    var kind: Kind
    var dark: Bool

    init(kind: Kind, dark: Bool) {
        self.kind = kind
        self.dark = dark
    }

    init(theme: IconTheme, systemDark: Bool) {
        let shade = switch theme.shade {
        case .automatic: systemDark
        case .light: false
        case .dark: true
        }
        switch theme.style {
        case .automatic: self.init(kind: .color, dark: systemDark)
        case .light: self.init(kind: .color, dark: false)
        case .dark: self.init(kind: .color, dark: true)
        case .clear: self.init(kind: .clear, dark: shade)
        case .tinted:
            // Rounded so dragging a slider doesn't fill the cache with near-identical icons.
            func step(_ value: Double) -> Double { (value * 50).rounded() / 50 }
            self.init(kind: .tinted(hue: step(theme.hue), saturation: step(theme.saturation), brightness: step(theme.brightness)), dark: shade)
        }
    }
}

/// Everything that decides what an icon looks like, so it doubles as the cache key.
struct IconRequest: Hashable {
    var path: String
    /// Changes when the app is updated, so its old icon isn't reused.
    var stamp: Double
    var look: IconLook
    /// Pixels per side.
    var pixels: Int
    /// Set when an icon pack draws this app.
    var art: PackArt?
}

/// Renders and caches icons off the main thread.
final class IconProvider: @unchecked Sendable {
    static let shared = IconProvider()

    /// `NSCache` needs an object for a key.
    private final class Key: NSObject {
        let request: IconRequest
        init(_ request: IconRequest) { self.request = request }
        override var hash: Int { request.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? Key)?.request == request }
    }

    private let cache = NSCache<Key, CGImage>()
    private let queue = OperationQueue()
    private let context = CIContext()

    private init() {
        cache.totalCostLimit = 200 << 20
        queue.maxConcurrentOperationCount = 6
        queue.qualityOfService = .userInitiated
    }

    /// The finished icon, if it has been drawn already. Safe to call while drawing a view.
    func cached(_ request: IconRequest) -> CGImage? { cache.object(forKey: Key(request)) }

    /// The same icon at whatever size was drawn last, to show until the right size is ready.
    func standIn(for request: IconRequest) -> CGImage? { cache.object(forKey: Key(Self.anySize(request))) }

    /// The key for the latest size drawn. Zero is never a real size.
    private static func anySize(_ request: IconRequest) -> IconRequest {
        var any = request
        any.pixels = 0
        return any
    }

    /// Carries a finished icon from the drawing thread to whoever is waiting.
    private final class Result: @unchecked Sendable { var image: CGImage? }

    /// Draws the icon in the background unless it is cached. Cancelling the task skips the work if it hasn't started.
    func image(_ request: IconRequest) async -> CGImage? {
        if let image = cached(request) { return image }
        let operation = BlockOperation(), result = Result()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                operation.addExecutionBlock { [unowned operation] in
                    guard !operation.isCancelled else { return }
                    autoreleasepool {
                        if let ready = self.cached(request) { result.image = ready; return }
                        guard let image = self.render(request) else { return }
                        result.image = image
                        self.cache.setObject(image, forKey: Key(request), cost: image.bytesPerRow * image.height)
                        self.cache.setObject(image, forKey: Key(Self.anySize(request)), cost: 0)
                    }
                }
                // Runs for cancelled operations too, so the continuation always resumes. The result doesn't come from
                // the cache, because macOS empties that when memory is short, which can be at any moment.
                operation.completionBlock = { continuation.resume(returning: result.image) }
                queue.addOperation(operation)
            }
        } onCancel: { operation.cancel() }
    }

    /// Forgets every icon, as macOS does when memory is short.
    func emptyCache() { cache.removeAllObjects() }

    /// Asks macOS for the icon in this look, and falls back to filters if it can't help.
    private func render(_ request: IconRequest) -> CGImage? {
        let url = URL(fileURLWithPath: request.path)
        let points = CGFloat(request.pixels) / 2
        // The system may hand back a larger 16-bit image than asked for, so bring it down to size.
        func system(_ dark: Bool, mono: Bool = false, tint: CGColor? = nil) -> CGImage? {
            IBCreateIcon(url, points, 2, dark ? .dark : .light, mono, tint).flatMap { Self.resized($0, to: request.pixels) }
        }
        if let art = request.art, let image = PackRenderer.render(art, look: request.look, pixels: request.pixels, original: { system($0) ?? self.plain(request) }) {
            return image
        }
        switch request.look.kind {
        case .color:
            return system(request.look.dark) ?? plain(request)
        case .clear:
            // The dark monochrome icon has a near-black backdrop, so its brightness works as a glyph mask.
            return (system(true, mono: true) ?? grayscale(request)).flatMap { Self.glass($0, dark: request.look.dark) }
        case .tinted(let hue, let saturation, let brightness):
            let color = NSColor(colorSpace: .sRGB, hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
            return system(request.look.dark, tint: color.cgColor) ?? tinted(request, color)
        }
    }

    // MARK: Fallbacks, if a macOS update removes the system renderer

    /// The ordinary icon, from public API.
    private func plain(_ request: IconRequest) -> CGImage? {
        let icon = NSWorkspace.shared.icon(forFile: request.path)
        var rect = CGRect(x: 0, y: 0, width: request.pixels, height: request.pixels)
        return icon.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    /// The ordinary icon after a Core Image filter.
    private func filtered(_ request: IconRequest, _ filter: (CIImage) -> CIImage) -> CGImage? {
        guard let image = plain(request).map(CIImage.init(cgImage:)) else { return nil }
        return context.createCGImage(filter(image), from: image.extent)
    }

    /// Stands in for a monochrome icon.
    private func grayscale(_ request: IconRequest) -> CGImage? {
        filtered(request) { $0.applyingFilter("CIPhotoEffectNoir") }
    }

    /// Stands in for a tinted icon.
    private func tinted(_ request: IconRequest, _ color: NSColor) -> CGImage? {
        filtered(request) { $0.applyingFilter("CIColorMonochrome", parameters: [kCIInputColorKey: CIColor(color: color)!, kCIInputIntensityKey: 1]) }
    }

    /// Redraws an image as a square of 8-bit pixels.
    static func resized(_ image: CGImage, to pixels: Int) -> CGImage? {
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
                                      space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return context.makeImage()
    }

    // MARK: Clear

    /// Turns a monochrome icon into white glyphs on translucent glass.
    static func glass(_ image: CGImage, dark: Bool) -> CGImage? {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let base: Float = dark ? 0.34 : 0.26
        for i in stride(from: 0, to: width * height * 4, by: 4) {
            let alpha = Float(pixels[i + 3]) / 255
            guard alpha > 0 else { continue }
            let luminance = (0.3 * Float(pixels[i]) + 0.59 * Float(pixels[i + 1]) + 0.11 * Float(pixels[i + 2])) / 255 / alpha
            // Translucent black is the drop shadow. Leave it, or it would become a white halo.
            if alpha < 0.6, luminance < 0.08 { continue }
            let glyph = min(1, max(0, (luminance - 0.18) / 0.62))
            let white = dark ? glyph * alpha : (base + (0.96 - base) * glyph) * alpha
            let out = (base + (0.96 - base) * glyph) * alpha
            let value = UInt8(min(white, out) * 255)
            pixels[i] = value; pixels[i + 1] = value; pixels[i + 2] = value
            pixels[i + 3] = UInt8(out * 255)
        }
        return context.makeImage()
    }
}
