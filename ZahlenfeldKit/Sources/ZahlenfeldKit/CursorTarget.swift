import Foundation

/// Where a drawn piece of a formula sits and which cursor positions belong to it.
public struct CursorTarget: Equatable, Sendable {
    public var frame: CGRect
    /// Cursor positions at the left and the right edge.
    public var before: Int, after: Int
    /// For brackets: the cursor positions between them.
    public var inside: ClosedRange<Int>?

    public init(frame: CGRect, before: Int, after: Int, inside: ClosedRange<Int>? = nil) {
        self.frame = frame; self.before = before; self.after = after; self.inside = inside
    }

    /// The cursor position for a tap, like in a text field: the nearest gap, inside the bracket that was hit.
    public static func position(at point: CGPoint, in targets: [CursorTarget]) -> Int? {
        if let hit = targets.first(where: { $0.inside == nil && $0.frame.contains(point) }) {
            return point.x < hit.frame.midX ? hit.before : hit.after
        }
        let bracket = targets.filter { $0.inside != nil && $0.frame.contains(point) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        var best: (position: Int, row: Double, distance: Double)?
        for target in targets {
            let row = max(target.frame.minY - point.y, point.y - target.frame.maxY, 0)
            for (position, x) in [(target.before, target.frame.minX), (target.after, target.frame.maxX)] {
                if let inside = bracket?.inside, !inside.contains(position) || target == bracket { continue }
                let distance = abs(point.x - x)
                if best.map({ (row, distance) < ($0.row, $0.distance) }) ?? true { best = (position, row, distance) }
            }
        }
        return best?.position ?? bracket?.inside?.lowerBound
    }
}
