import Foundation

/// The icon styles of iOS. Automatic follows the system between light and dark.
public enum IconStyle: String, Codable, CaseIterable, Sendable {
    case automatic, light, dark, clear, tinted
}

/// Light or dark, or whichever the system uses.
public enum Shade: String, Codable, CaseIterable, Sendable {
    case automatic, light, dark
}

/// The launcher's own style: its background, search field, folders and buttons.
public enum Look: String, Codable, CaseIterable, Sendable {
    case glass, sequoia, linen

    /// The built-in icon pack that matches, if the app comes with it. No packs are included at the moment, and
    /// without one apps keep their own icons.
    public var packID: String? {
        switch self {
        case .glass: nil
        case .sequoia: "com.launchstation.flat"
        case .linen: "com.launchstation.skeuomorphic"
        }
    }
}

/// Everything about appearance. Decoding never fails: anything missing or out of range gets its default.
public struct IconTheme: Codable, Hashable, Sendable {
    public var style: IconStyle = .automatic
    /// Whether clear and tinted icons use a light or dark backdrop.
    public var shade: Shade = .automatic
    public var hue: Double = 0.6
    public var saturation: Double = 0.75
    public var brightness: Double = 0.95
    public var largeIcons = false
    public var look: Look = .glass
    /// An icon pack's ID, or one of the two values below.
    public var pack = Self.matchTheme

    /// Use the icon pack that goes with the look.
    public static let matchTheme = "match"
    /// Use the icons apps come with.
    public static let appIcons = "original"

    /// The pack to look for, or nil for the icons apps come with.
    public var packID: String? {
        switch pack {
        case Self.appIcons: nil
        case Self.matchTheme: look.packID
        default: pack
        }
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style = (try? c.decode(IconStyle.self, forKey: .style)) ?? .automatic
        shade = (try? c.decode(Shade.self, forKey: .shade)) ?? .automatic
        hue = ((try? c.decode(Double.self, forKey: .hue)) ?? 0.6).clamped(0...1)
        saturation = ((try? c.decode(Double.self, forKey: .saturation)) ?? 0.75).clamped(0...1)
        brightness = ((try? c.decode(Double.self, forKey: .brightness)) ?? 0.95).clamped(0...1)
        largeIcons = (try? c.decode(Bool.self, forKey: .largeIcons)) ?? false
        look = (try? c.decode(Look.self, forKey: .look)) ?? .glass
        pack = (try? c.decode(String.self, forKey: .pack)) ?? Self.matchTheme
    }
}

/// Slots on a page, kept within a sensible range.
public struct GridSize: Codable, Hashable, Sendable {
    public static let columnRange = 4...12
    public static let rowRange = 3...8
    public var columns: Int
    public var rows: Int
    public var capacity: Int { columns * rows }

    public init(columns: Int = 7, rows: Int = 5) {
        self.columns = columns.clamped(Self.columnRange)
        self.rows = rows.clamped(Self.rowRange)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(columns: (try? c.decode(Int.self, forKey: .columns)) ?? 7,
                  rows: (try? c.decode(Int.self, forKey: .rows)) ?? 5)
    }
}

/// A keyboard shortcut, with the text to show for it.
public struct Hotkey: Codable, Hashable, Sendable {
    public var keyCode: UInt32
    /// Carbon modifier flags.
    public var modifiers: UInt32
    public var label: String

    public init(keyCode: UInt32, modifiers: UInt32, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }
}

/// All settings. Decoding never fails, so a damaged value costs only itself.
public struct Preferences: Codable, Equatable, Sendable {
    public var theme = IconTheme()
    public var grid = GridSize()
    public var gestureEnabled = true
    public var gesture: TrackpadGesture = .swipeDown
    public var hotkey: Hotkey? = Hotkey(keyCode: 37, modifiers: 0x0100 | 0x0800, label: "⌥⌘L")
    public var searchHidden = false
    public var windowed = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = Preferences()
        theme = (try? c.decode(IconTheme.self, forKey: .theme)) ?? base.theme
        grid = (try? c.decode(GridSize.self, forKey: .grid)) ?? base.grid
        gestureEnabled = (try? c.decode(Bool.self, forKey: .gestureEnabled)) ?? base.gestureEnabled
        gesture = (try? c.decode(TrackpadGesture.self, forKey: .gesture)) ?? base.gesture
        // Absent means the user turned the shortcut off.
        hotkey = try? c.decodeIfPresent(Hotkey.self, forKey: .hotkey)
        searchHidden = (try? c.decode(Bool.self, forKey: .searchHidden)) ?? false
        windowed = (try? c.decode(Bool.self, forKey: .windowed)) ?? false
    }
}

extension Comparable {
    /// The nearest value inside the range.
    public func clamped(_ range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
