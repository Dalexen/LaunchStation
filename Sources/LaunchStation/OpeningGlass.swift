import LaunchStationCore
import SwiftUI

/// Where the opening animation is: about to start, running, or over.
enum Opening { case waiting, spreading, done }

/// A sheet of glass that starts at the edges of the screen and zooms in until it closes over the
/// center, behind the icons.
///
/// The glass itself is a plain rectangle with a mask. Glass cut to a custom outline, or an edge glow
/// blurred afresh for every frame, is far too slow to animate at this size.
struct OpeningGlass: View, Animatable {
    let size: CGSize
    /// 0 is just off the edges of the screen, 1 covers everything.
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let scale = max(0, 1.1 * (1 - progress))
        // The animation slows down at the end, and a small bright oval would hang in the center.
        // So the edge fades and the glass fills in while the opening is still large.
        let edge = ((scale - 0.3) / 0.4).clamped(0...1)
        let filled = 1 - ((scale - 0.2) / 0.45).clamped(0...1)
        let hole = Hole(scale: scale)
        ZStack {
            Color.clear.glassEffect(.clear, in: Rectangle())
                .mask {
                    ZStack {
                        hole.fill(style: FillStyle(eoFill: true))
                        Rectangle().opacity(filled)
                    }
                }
                // The glow below is larger than the screen and would stretch this with it.
                .frame(width: size.width, height: size.height)
            if edge > 0 {
                Image(decorative: EdgeLight.image(for: size), scale: 1)
                    .resizable()
                    .frame(width: size.width + EdgeLight.margin * 2, height: size.height + EdgeLight.margin * 2)
                    .scaleEffect(scale)
                    .opacity(edge)
                Hole.outline(size, scale: scale).stroke(.white.opacity(0.8 * edge), lineWidth: 2)
                    .frame(width: size.width, height: size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Everything except a rounded opening in the middle.
    fileprivate struct Hole: Shape {
        let scale: CGFloat

        func path(in rect: CGRect) -> Path {
            var path = Path(rect)
            if scale > 0 { path.addPath(Self.outline(rect.size, scale: scale)) }
            return path
        }

        static func outline(_ size: CGSize, scale: CGFloat) -> Path {
            let width = size.width * scale, height = size.height * scale
            return Path(roundedRect: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height),
                        cornerRadius: min(width, height) * 0.3, style: .continuous)
        }
    }
}

/// Light caught in the curved edge of the glass: a soft glow and a thin rainbow around the opening.
/// Drawn once for each screen size, then only scaled.
@MainActor private enum EdgeLight {
    static let margin: CGFloat = 110
    private static var cached: (size: CGSize, image: CGImage)?

    /// The drawing for a screen size, made on first use.
    static func image(for size: CGSize) -> CGImage {
        if let cached, cached.size == size { return cached.image }
        let renderer = ImageRenderer(content: Drawing(size: size))
        renderer.scale = 1
        guard let image = renderer.cgImage else { return CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()! }
        cached = (size, image)
        return image
    }

    /// The glow and rainbow, blurred. Too slow to draw for every frame.
    private struct Drawing: View {
        let size: CGSize

        var body: some View {
            let outline = OpeningGlass.Hole.outline(size, scale: 1).offsetBy(dx: margin, dy: margin)
            let full = CGSize(width: size.width + margin * 2, height: size.height + margin * 2)
            ZStack {
                outline.stroke(.white.opacity(0.4), lineWidth: 80).blur(radius: 26)
                outline.stroke(rainbow, lineWidth: 34).blur(radius: 9).opacity(0.65)
            }
            .frame(width: full.width, height: full.height)
            // Only on the glass, not in the opening.
            .mask {
                Path { $0.addRect(CGRect(origin: .zero, size: full)); $0.addPath(outline) }.fill(style: FillStyle(eoFill: true))
            }
        }

        private var rainbow: AngularGradient {
            AngularGradient(colors: [
                Color(red: 0.4, green: 0.85, blue: 1), Color(red: 0.75, green: 0.6, blue: 1), Color(red: 1, green: 0.6, blue: 0.75),
                Color(red: 1, green: 0.85, blue: 0.55), Color(red: 0.6, green: 1, blue: 0.8), Color(red: 0.4, green: 0.85, blue: 1),
            ], center: .center)
        }
    }
}

/// Icons come in from beyond the screen's corners and settle into the grid, as Launchpad's did,
/// and go back out the same way.
struct Zoom: ViewModifier {
    let isOut: Bool
    let isClosing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isOut && !reduceMotion ? (isClosing ? 1.25 : 1.6) : 1)
            .opacity(isOut ? 0 : 1)
            .animation(isClosing ? .easeIn(duration: 0.17) : .smooth(duration: 0.5), value: isOut)
    }
}
