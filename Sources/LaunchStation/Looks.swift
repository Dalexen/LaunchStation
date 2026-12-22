import LaunchStationCore
import SwiftUI

/// How each theme is drawn. The themes themselves are defined in `LaunchStationCore`.
extension Look {
    var name: String {
        switch self {
        case .glass: "Liquid Glass"
        case .sequoia: "Sequoia"
        case .linen: "Lion"
        }
    }
    /// How much the blurred desktop is darkened.
    var dimming: Double { self == .glass ? 0.12 : 0.22 }
    var folderRadius: CGFloat {
        switch self {
        case .glass: 36
        case .sequoia: 24
        case .linen: 12
        }
    }
}

// MARK: - Linen

/// Dark woven cloth, in the spirit of Mac OS X Lion. The weave is drawn here, not copied from Apple.
struct LinenBackground: View {
    var body: some View {
        ZStack {
            Image(decorative: Self.weave, scale: 2).resizable(resizingMode: .tile)
            // Light from above, darker toward the edges.
            RadialGradient(colors: [.white.opacity(0.09), .clear, .black.opacity(0.45)], center: .init(x: 0.5, y: 0.25), startRadius: 0, endRadius: 1100)
        }
    }

    static let weave: CGImage = {
        let side = 512
        var random = SplitMix(state: 7)
        // Threads vary in brightness along their length. Smoothing wraps around so the tile has no seams.
        func threads() -> [Float] {
            var out = [Float](repeating: 0, count: side * side)
            for line in 0..<side {
                let tone = random.next() * 0.55
                let raw = (0..<side).map { _ in random.next() }
                var sum = raw[0..<24].reduce(0, +)
                for i in 0..<side {
                    out[line * side + i] = tone + sum / 24 * 2.4
                    sum += raw[(i + 24) % side] - raw[i]
                }
            }
            return out
        }
        let across = threads(), down = threads()
        var pixels = [UInt8](repeating: 0, count: side * side)
        for y in 0..<side {
            for x in 0..<side {
                let grain = random.next() * 0.35
                pixels[y * side + x] = UInt8(min(255, max(0, 50 + 12 * (across[y * side + x] + down[x * side + y] + grain))))
            }
        }
        let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        return context.makeImage()!
    }()

    /// A fixed seed, so the cloth looks the same every time.
    private struct SplitMix {
        var state: UInt64
        /// -1...1
        mutating func next() -> Float {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Float((z ^ (z >> 31)) >> 40) / Float(1 << 23) - 1
        }
    }
}

// MARK: - Surfaces

extension View {
    /// The search field's background in a theme.
    @ViewBuilder func searchSurface(_ look: Look) -> some View {
        switch look {
        case .glass: glassEffect(.regular, in: Capsule())
        case .sequoia:
            background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
        case .linen:
            background(Capsule().fill(Color.black.opacity(0.42).shadow(.inner(color: .black.opacity(0.8), radius: 3, y: 2))))
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [.black.opacity(0.5), .white.opacity(0.22)], startPoint: .top, endPoint: .bottom)))
        }
    }

    /// The background of an open folder or the Customize panel in a theme.
    @ViewBuilder func panelSurface(_ look: Look, radius: CGFloat, dark: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        switch look {
        case .glass: glassEffect(dark ? .regular.tint(.black.opacity(0.35)) : .regular, in: shape)
        case .sequoia:
            background(.ultraThinMaterial, in: shape)
                .background(dark ? .black.opacity(0.35) : .white.opacity(0.08), in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.75))
        case .linen:
            background { LinenBackground().overlay(.black.opacity(0.32)).clipShape(shape).shadow(color: .black.opacity(0.7), radius: 16, y: 6) }
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom)))
        }
    }

    /// A toolbar button in a theme.
    @ViewBuilder func chromeButton(_ look: Look, prominent: Bool = false) -> some View {
        switch look {
        case .glass where prominent: buttonStyle(.glassProminent).buttonBorderShape(.capsule)
        case .glass: buttonStyle(.glass).buttonBorderShape(.capsule)
        default: buttonStyle(ClassicButton(look: look, prominent: prominent))
        }
    }
}

/// The buttons of the themes without glass.
struct ClassicButton: ButtonStyle {
    let look: Look
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: look == .linen ? 5 : 8, style: .continuous)
        configuration.label
            .padding(.horizontal, 12).frame(height: 28)
            .background {
                if look == .linen {
                    shape.fill(LinearGradient(colors: prominent ? [Color(red: 0.42, green: 0.62, blue: 0.93), Color(red: 0.16, green: 0.36, blue: 0.78)]
                                              : [Color(white: 0.42), Color(white: 0.24)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.6), radius: 1, y: 1)
                } else {
                    shape.fill(prominent ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.white.opacity(0.16)))
                }
            }
            .overlay(shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.75))
            .brightness(configuration.isPressed ? -0.12 : 0)
            .contentShape(shape)
    }
}

// MARK: - Choosing one

/// A row of small previews for choosing a theme.
struct LookPicker: View {
    @Bindable var store: Store

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Look.allCases, id: \.self) { look in
                let selected = store.preferences.theme.look == look
                Button { store.preferences.theme.look = look } label: {
                    VStack(spacing: 5) {
                        LookPreview(look: look).frame(height: 74)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? Color.accentColor : .primary.opacity(0.2), lineWidth: selected ? 3 : 1))
                        Text(look.name).font(.system(size: 12, weight: selected ? .semibold : .regular))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(look.name) theme")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// A miniature launcher in one theme.
private struct LookPreview: View {
    let look: Look

    var body: some View {
        ZStack {
            switch look {
            case .glass:
                LinearGradient(colors: [Color(red: 0.35, green: 0.65, blue: 1), Color(red: 0.55, green: 0.35, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .sequoia:
                LinearGradient(colors: [Color(red: 0.62, green: 0.38, blue: 0.24), Color(red: 0.2, green: 0.24, blue: 0.36)], startPoint: .top, endPoint: .bottom)
            case .linen: LinenBackground()
            }
            VStack(spacing: 7) {
                RoundedRectangle(cornerRadius: look == .sequoia ? 2.5 : 5).fill(look == .linen ? .black.opacity(0.5) : .white.opacity(0.35))
                    .overlay(RoundedRectangle(cornerRadius: look == .sequoia ? 2.5 : 5).strokeBorder(.white.opacity(look == .glass ? 0.8 : 0.3), lineWidth: 0.75))
                    .frame(width: 52, height: 10)
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: 9) {
                        ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 3.5).fill(.white.opacity(0.85)).frame(width: 14, height: 14) }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
