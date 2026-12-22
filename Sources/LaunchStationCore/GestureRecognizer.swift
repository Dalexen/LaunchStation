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

/// Recognizes four-finger swipes and pinches from raw touch frames. A pinch may use all five fingers, as in macOS.
public struct GestureRecognizer: Sendable {
    /// How far the hand must travel, as a share of the trackpad's height.
    public var swipeDistance = 0.15
    /// Trackpads are about one and a half times as wide as they are tall.
    public var aspect = 1.5
    /// How much closer together or further apart the fingers must get.
    public var pinchRatio = 0.25
    public var maxDuration = 1.0

    private var start: (time: Double, touches: [Int: SIMD2<Double>], center: SIMD2<Double>, spread: Double)?
    /// After firing, wait until the hand lifts.
    private var blocked = false

    public init() {}

    private static func length(_ v: SIMD2<Double>) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }

    /// Takes one frame of touches and returns a gesture at the moment it is recognized. Time is in seconds.
    public mutating func feed(_ touches: [Touch], at time: Double) -> TrackpadGesture? {
        if touches.count <= 1 { blocked = false }
        guard !blocked, (4...5).contains(touches.count) else { start = nil; return nil }

        let count = Double(touches.count)
        let points = touches.map { SIMD2($0.x * aspect, $0.y) }
        let center = points.reduce(.zero, +) / count
        let spread = points.reduce(0) { $0 + Self.length($1 - center) } / count
        guard let start, start.touches.count == touches.count, touches.allSatisfy({ start.touches[$0.id] != nil }),
              time >= start.time, time - start.time <= maxDuration else {
            self.start = (time, Dictionary(zip(touches.map(\.id), points), uniquingKeysWith: { a, _ in a }), center, spread)
            return nil
        }

        let moved = center - start.center
        let ratio = start.spread > 0.02 ? spread / start.spread : 1
        // How far the slowest finger went along with the hand: nearly all the way in a swipe, but in a pinch the thumb
        // stays behind or comes the other way. Distance can't tell them apart, because a pinching hand drifts.
        let distance = Self.length(moved)
        let slowest = zip(touches, points).map { touch, point in
            let step = point - start.touches[touch.id]!
            return distance > 0 ? (step.x * moved.x + step.y * moved.y) / (distance * distance) : 0
        }.min() ?? 0
        let swipe = max(abs(moved.x), abs(moved.y)) / swipeDistance, pinch = abs(ratio - 1) / pinchRatio
        var result: TrackpadGesture?
        if pinch >= 1, slowest < 0.5 {
            result = ratio < 1 ? .pinchIn : .pinchOut
        } else if swipe >= 1, slowest >= 0.5, touches.count == 4 {
            if abs(moved.y) > abs(moved.x) * 1.5 { result = moved.y > 0 ? .swipeUp : .swipeDown }
            else if abs(moved.x) > abs(moved.y) * 1.5 { result = moved.x > 0 ? .swipeRight : .swipeLeft }
        }
        if result != nil { blocked = true; self.start = nil }
        return result
    }
}
