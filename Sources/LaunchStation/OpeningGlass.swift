import SwiftUI

enum Opening { case waiting, spreading, done }

/// Four sheets of glass slide in from the corners and melt together in the middle.
struct OpeningGlass: View {
    let size: CGSize
    let opening: Opening

    var body: some View {
        let waiting = opening == .waiting
        // Each ends past the middle, so they overlap and the last seam disappears.
        let sheet = CGSize(width: size.width * 0.78, height: size.height * 0.78)
        GlassEffectContainer(spacing: 90) {
            ZStack {
                ForEach(0..<4, id: \.self) { corner in
                    let x: CGFloat = corner % 2 == 0 ? -1 : 1, y: CGFloat = corner < 2 ? -1 : 1
                    let shape = RoundedRectangle(cornerRadius: 130, style: .continuous)
                    Color.clear
                        .frame(width: sheet.width, height: sheet.height)
                        .glassEffect(.clear, in: shape)
                        // Gone by the time the sheets meet, or the seams would show as a cross.
                        .overlay { bevel(shape).opacity(waiting ? 1 : 0).animation(.easeIn(duration: 0.17), value: waiting) }
                        // From just peeking in at the corner to covering its quarter and more.
                        .offset(x: x * (waiting ? size.width * 0.8 : size.width * 0.22), y: y * (waiting ? size.height * 0.8 : size.height * 0.22))
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    /// Light caught in the curved edge: a soft glow inside, a thin rainbow, and a sharp highlight.
    private func bevel(_ shape: RoundedRectangle) -> some View {
        ZStack {
            shape.strokeBorder(.white.opacity(0.3), lineWidth: 46).blur(radius: 20)
            shape.inset(by: 7).strokeBorder(Self.rainbow, lineWidth: 12).blur(radius: 6).opacity(0.55)
            shape.strokeBorder(.white.opacity(0.8), lineWidth: 2)
        }
        .clipShape(shape)
        .blendMode(.plusLighter)
    }

    private static let rainbow = AngularGradient(colors: [
        Color(red: 0.4, green: 0.85, blue: 1), Color(red: 0.75, green: 0.6, blue: 1), Color(red: 1, green: 0.6, blue: 0.75),
        Color(red: 1, green: 0.85, blue: 0.55), Color(red: 0.6, green: 1, blue: 0.8), Color(red: 0.4, green: 0.85, blue: 1),
    ], center: .center)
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
