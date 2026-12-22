import CoreGraphics
import Foundation

/// Recognizes Mission Control from outside. macOS has no public way to ask.
public enum MissionControl {
    /// Judges from the window list. While Mission Control is open, macOS adds windows as wide as the
    /// screen just below the Dock's own level, 20: a strip for the Spaces and one for everything else.
    /// They belong to WindowManager on macOS 27, and to the Dock before that.
    public static func isOpen(windows: [[String: Any]], screens: [CGSize]) -> Bool {
        windows.contains { window in
            guard ["Dock", "WindowManager"].contains(window[kCGWindowOwnerName as String] as? String),
                  let level = window[kCGWindowLayer as String] as? Int, (1..<20).contains(level),
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? Double else { return false }
            return screens.contains { width >= $0.width - 1 }
        }
    }
}

/// Decides swipe by swipe, so the Dock never gets half of one: a swipe that closes the launcher
/// is still dropped to its end, and one that opened it is let through to its end.
public struct SwipeFilter: Sendable {
    public var isBlocking = false
    public private(set) var isDropping = false

    public init() {}

    /// The phase is a set of flags: 1 began, 2 changed, 4 ended, 8 cancelled.
    public mutating func feed(phase: Int64) -> Bool {
        if phase & 1 != 0 { isDropping = isBlocking }
        let drop = isDropping
        if phase & (4 | 8) != 0 { isDropping = false }
        return drop
    }
}
