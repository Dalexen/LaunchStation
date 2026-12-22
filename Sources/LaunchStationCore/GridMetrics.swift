import CoreGraphics
import Foundation

/// Geometry shared by drawing and hit testing, so they can't disagree.
public struct GridMetrics: Equatable, Sendable {
    public var frame: CGRect
    public var columns: Int
    public var rows: Int

    public init(frame: CGRect, columns: Int, rows: Int) {
        self.frame = frame
        self.columns = max(1, columns)
        self.rows = max(1, rows)
    }

    public var cell: CGSize {
        CGSize(width: frame.width / CGFloat(columns), height: frame.height / CGFloat(rows))
    }

    /// Icon size for the cells. Large icons use the room the names would take.
    public func iconSize(large: Bool) -> CGFloat {
        let share: CGFloat = large ? 0.80 : 0.64
        return max(16, min(cell.width * share, cell.height * share, large ? 160 : 128)).rounded()
    }

    /// The middle of a slot. Slots count along rows, from the top left.
    public func center(_ index: Int) -> CGPoint {
        CGPoint(x: frame.minX + (CGFloat(index % columns) + 0.5) * cell.width,
                y: frame.minY + (CGFloat(index / columns) + 0.5) * cell.height)
    }

    /// The slot under a point. Points in the margins count as the nearest slot when clamping.
    public func slot(at point: CGPoint, clamping: Bool = false) -> Int? {
        guard clamping || frame.contains(point) else { return nil }
        let column = Int(((point.x - frame.minX) / cell.width).rounded(.down)).clamped(0...(columns - 1))
        let row = Int(((point.y - frame.minY) / cell.height).rounded(.down)).clamped(0...(rows - 1))
        return row * columns + column
    }
}
