import SwiftUI

enum Opening { case waiting, spreading, done }

/// A drop of glass that falls from the top of the screen and spreads until it covers everything,
/// bending what's under it as its thick edge passes.
struct OpeningGlass: View {
    let size: CGSize
    let opening: Opening

    var body: some View {
        let small = opening == .waiting
        let shape = RoundedRectangle(cornerRadius: small ? 55 : 120, style: .continuous)
        Color.clear
            // Ends past the screen's edges, so the rim runs off it.
            .frame(width: small ? 200 : size.width * 1.2, height: small ? 110 : size.height * 1.28)
            .glassEffect(.clear, in: shape)
            .overlay { bevel(shape).blendMode(.plusLighter) }
            .shadow(color: .black.opacity(0.45), radius: 50, y: 24)
            .position(x: size.width / 2, y: small ? size.height * 0.02 : size.height / 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
    }

    /// Light caught in the curved edge: a soft glow inside, a thin rainbow, and a sharp highlight.
    private func bevel(_ shape: RoundedRectangle) -> some View {
        ZStack {
            shape.strokeBorder(.white.opacity(0.34), lineWidth: 46).blur(radius: 20)
            shape.inset(by: 7).strokeBorder(Self.rainbow, lineWidth: 12).blur(radius: 5).opacity(0.6)
            shape.strokeBorder(Self.highlight, lineWidth: 3)
        }
        .clipShape(shape)
    }

    private static let rainbow = AngularGradient(colors: [
        Color(red: 0.4, green: 0.85, blue: 1), Color(red: 0.75, green: 0.6, blue: 1), Color(red: 1, green: 0.6, blue: 0.75),
        Color(red: 1, green: 0.85, blue: 0.55), Color(red: 0.6, green: 1, blue: 0.8), Color(red: 0.4, green: 0.85, blue: 1),
    ], center: .center)
    private static let highlight = LinearGradient(stops: [
        .init(color: .white, location: 0), .init(color: .white.opacity(0.25), location: 0.35),
        .init(color: .white.opacity(0.25), location: 0.65), .init(color: .white.opacity(0.95), location: 1),
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Each icon drops into place as the glass reaches it.
struct Arrival: ViewModifier {
    let waiting: Bool
    /// 0 where the drop starts, 1 at the far corners.
    let distance: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(waiting ? 0.35 : 1)
            .offset(y: waiting ? -70 : 0)
            .opacity(waiting ? 0 : 1)
            .animation(waiting || reduceMotion ? nil : .spring(duration: 0.46, bounce: 0.34).delay(0.03 + 0.3 * distance), value: waiting)
    }
}
