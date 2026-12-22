import SwiftUI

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
