import Foundation

/// A gesture with several fingers.
public enum TrackpadGesture: String, Codable, CaseIterable, Sendable {
    case swipeDown, swipeUp, swipeLeft, swipeRight, pinchIn, pinchOut

    /// The gesture that undoes this one.
    public var opposite: TrackpadGesture {
        switch self {
        case .swipeDown: .swipeUp
        case .swipeUp: .swipeDown
        case .swipeLeft: .swipeRight
        case .swipeRight: .swipeLeft
        case .pinchIn: .pinchOut
        case .pinchOut: .pinchIn
        }
    }
}

/// One finger on the trackpad.
public struct Touch: Sendable, Equatable {
    public var id: Int
    /// 0...1 from the left and from the bottom of the trackpad.
    public var x: Double
    public var y: Double

    public init(id: Int, x: Double, y: Double) {
        self.id = id
        self.x = x
        self.y = y
    }
}

/// Recognizes four-finger swipes and pinches from raw touch frames.
public struct GestureRecognizer: Sendable {
    public var fingers = 4
    /// How far the hand must travel, as a share of the trackpad's height.
    public var swipeDistance = 0.15
    /// Trackpads are about one and a half times as wide as they are tall.
    public var aspect = 1.5
    public var pinchRatio = 0.28
    public var maxDuration = 1.0

    private var start: (time: Double, ids: Set<Int>, x: Double, y: Double, spread: Double)?
    /// After firing, or after a fifth finger, wait until the hand lifts.
    private var blocked = false

    public init() {}

    /// Takes one frame of touches and returns a gesture at the moment it is recognized. Time is in seconds.
    public mutating func feed(_ touches: [Touch], at time: Double) -> TrackpadGesture? {
        if touches.count <= 1 { blocked = false }
        if touches.count > fingers { blocked = true }
        guard !blocked, touches.count == fingers else { start = nil; return nil }

        let count = Double(fingers)
        let x = touches.reduce(0) { $0 + $1.x } / count * aspect
        let y = touches.reduce(0) { $0 + $1.y } / count
        let spread = touches.reduce(0) { $0 + hypot($1.x * aspect - x, $1.y - y) } / count
        let ids = Set(touches.map(\.id))
        guard let start, start.ids == ids, time >= start.time, time - start.time <= maxDuration else {
            self.start = (time, ids, x, y, spread)
            return nil
        }

        let dx = x - start.x, dy = y - start.y
        let ratio = start.spread > 0.02 ? spread / start.spread : 1
        // Fingers bunch up during a fast swipe, so weigh the two against each other: whichever
        // has gone further wins, and a pinch has to stay roughly in place.
        let swipe = max(abs(dx), abs(dy)) / swipeDistance, pinch = abs(ratio - 1) / pinchRatio
        var result: TrackpadGesture?
        if swipe >= 1, swipe > pinch {
            if abs(dy) > abs(dx) * 1.5 { result = dy > 0 ? .swipeUp : .swipeDown }
            else if abs(dx) > abs(dy) * 1.5 { result = dx > 0 ? .swipeRight : .swipeLeft }
        } else if pinch >= 1, swipe < 0.5 {
            result = ratio < 1 ? .pinchIn : .pinchOut
        }
        if result != nil { blocked = true; self.start = nil }
        return result
    }
}
