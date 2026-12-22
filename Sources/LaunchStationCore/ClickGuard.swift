import CoreGraphics
import Foundation

/// Decides whether a press on an app was meant. An app only opens if the mouse went down and up on the
/// same spot while the launcher was standing still. Times are in seconds, on any steady clock.
public struct ClickGuard: Sendable {
    /// Icons are still zooming into place for this long after opening.
    public static let openingTime = 0.3
    /// A trackpad can click by accident during a four-finger gesture, and just after one.
    public static let gestureTime = 0.35
    /// Fingers wobble a little during a click.
    public static let wobble = 8.0

    private var opened: Double?
    private var handIsDown = false
    private var gestured = -Double.infinity
    private var press: (point: CGPoint, time: Double, isMeant: Bool)?
    private var release: (time: Double, isMeant: Bool)?

    public init() {}

    public mutating func open(at time: Double) { opened = time; press = nil; release = nil }
    public mutating func close() { opened = nil }
    /// Four or more fingers came down on the trackpad, or lifted.
    public mutating func hand(isDown: Bool, at time: Double) { handIsDown = isDown; gestured = time }

    /// `isMoving` is true while the pages are sliding.
    public mutating func mouseDown(at point: CGPoint, time: Double, isMoving: Bool) {
        let isOpen = opened.map { time - $0 >= Self.openingTime } ?? false
        press = (point, time, isOpen && !isMoving && !handIsDown && time - gestured >= Self.gestureTime)
    }

    public mutating func mouseUp(at point: CGPoint, time: Double) {
        let isMeant = press.map { $0.isMeant && hypot(point.x - $0.point.x, point.y - $0.point.y) <= Self.wobble && gestured < $0.time } ?? false
        press = nil
        release = (time, isMeant)
    }

    /// Asked when a button fires. Without a recent mouse click it came from the keyboard or VoiceOver, which is always meant.
    public func allows(at time: Double) -> Bool {
        guard opened != nil else { return false }
        guard let release, time - release.time < 0.25 else { return true }
        return release.isMeant
    }
}
