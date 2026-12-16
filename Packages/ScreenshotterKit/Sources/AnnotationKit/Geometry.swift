import CoreGraphics
import Foundation

// MARK: - Point arithmetic

public extension CGPoint {
    static func + (lhs: CGPoint, rhs: CGPoint) -> CGPoint { CGPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
    static func - (lhs: CGPoint, rhs: CGPoint) -> CGPoint { CGPoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y) }
    static func * (lhs: CGPoint, rhs: CGFloat) -> CGPoint { CGPoint(x: lhs.x * rhs, y: lhs.y * rhs) }
    static func / (lhs: CGPoint, rhs: CGFloat) -> CGPoint { CGPoint(x: lhs.x / rhs, y: lhs.y / rhs) }

    func distance(to other: CGPoint) -> CGFloat { hypot(other.x - x, other.y - y) }

    var length: CGFloat { hypot(x, y) }

    func offsetBy(dx: CGFloat, dy: CGFloat) -> CGPoint { CGPoint(x: x + dx, y: y + dy) }

    func rounded(toScale scale: CGFloat) -> CGPoint {
        guard scale > 0 else { return self }
        return CGPoint(x: (x * scale).rounded() / scale, y: (y * scale).rounded() / scale)
    }
}

// MARK: - Rect helpers

public extension CGRect {
    /// Creates a normalized rectangle spanning two arbitrary corner points.
    init(corner a: CGPoint, corner b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    var center: CGPoint { CGPoint(x: midX, y: midY) }

    /// Rounds the rectangle outward so that its edges land on whole pixels at `scale`.
    func pixelAligned(scale: CGFloat) -> CGRect {
        guard scale > 0, !isNull, !isInfinite else { return self }
        let minX = (self.minX * scale).rounded() / scale
        let minY = (self.minY * scale).rounded() / scale
        let maxX = (self.maxX * scale).rounded() / scale
        let maxY = (self.maxY * scale).rounded() / scale
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    /// Converts a rect in points to integral pixel coordinates.
    func pixelRect(scale: CGFloat) -> CGRect {
        let aligned = pixelAligned(scale: scale)
        return CGRect(
            x: (aligned.minX * scale).rounded(),
            y: (aligned.minY * scale).rounded(),
            width: (aligned.width * scale).rounded(),
            height: (aligned.height * scale).rounded()
        )
    }

    /// Clamps the rectangle so it lies fully inside `bounds`, preserving its size when possible.
    func clampedInside(_ bounds: CGRect) -> CGRect {
        var result = self
        result.size.width = min(result.width, bounds.width)
        result.size.height = min(result.height, bounds.height)
        result.origin.x = min(max(result.minX, bounds.minX), bounds.maxX - result.width)
        result.origin.y = min(max(result.minY, bounds.minY), bounds.maxY - result.height)
        return result
    }

    func scaled(by factor: CGFloat) -> CGRect {
        CGRect(x: minX * factor, y: minY * factor, width: width * factor, height: height * factor)
    }
}

// MARK: - Geometry functions

public enum Geometry {
    /// Shortest distance from `point` to the segment `a`–`b`.
    public static func distance(from point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let ab = b - a
        let lengthSquared = ab.x * ab.x + ab.y * ab.y
        guard lengthSquared > .ulpOfOne else { return point.distance(to: a) }
        let t = max(0, min(1, ((point.x - a.x) * ab.x + (point.y - a.y) * ab.y) / lengthSquared))
        let projection = CGPoint(x: a.x + t * ab.x, y: a.y + t * ab.y)
        return point.distance(to: projection)
    }

    /// Shortest distance from `point` to a polyline.
    public static func distance(from point: CGPoint, toPolyline points: [CGPoint]) -> CGFloat {
        guard let first = points.first else { return .infinity }
        guard points.count > 1 else { return point.distance(to: first) }
        var best = CGFloat.infinity
        for index in 1..<points.count {
            best = min(best, distance(from: point, toSegment: points[index - 1], points[index]))
        }
        return best
    }

    /// Snaps the vector `start → end` to the nearest multiple of `step` radians (default 45°).
    public static func constrainAngle(from start: CGPoint, to end: CGPoint, step: CGFloat = .pi / 4) -> CGPoint {
        let delta = end - start
        let length = delta.length
        guard length > 0 else { return end }
        let angle = atan2(delta.y, delta.x)
        let snapped = (angle / step).rounded() * step
        return CGPoint(x: start.x + cos(snapped) * length, y: start.y + sin(snapped) * length)
    }

    /// Returns the point that makes `anchor → point` a square (equal width and height).
    public static func squareCorner(anchor: CGPoint, point: CGPoint) -> CGPoint {
        let dx = point.x - anchor.x
        let dy = point.y - anchor.y
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: anchor.x + (dx < 0 ? -side : side), y: anchor.y + (dy < 0 ? -side : side))
    }

    /// Evaluates a quadratic Bézier curve.
    public static func quadPoint(_ p0: CGPoint, _ c: CGPoint, _ p1: CGPoint, t: CGFloat) -> CGPoint {
        let mt = 1 - t
        return CGPoint(
            x: mt * mt * p0.x + 2 * mt * t * c.x + t * t * p1.x,
            y: mt * mt * p0.y + 2 * mt * t * c.y + t * t * p1.y
        )
    }

    /// Samples a quadratic Bézier curve into a polyline.
    public static func sampleQuad(_ p0: CGPoint, _ c: CGPoint, _ p1: CGPoint, segments: Int = 24) -> [CGPoint] {
        (0...segments).map { quadPoint(p0, c, p1, t: CGFloat($0) / CGFloat(segments)) }
    }

    /// The control point of a quadratic curve that passes through `through` at t = 0.5.
    public static func quadControl(start: CGPoint, end: CGPoint, through mid: CGPoint) -> CGPoint {
        CGPoint(x: 2 * mid.x - (start.x + end.x) / 2, y: 2 * mid.y - (start.y + end.y) / 2)
    }

    /// Removes points closer than `minimumDistance` to the previously kept point.
    public static func simplify(_ points: [CGPoint], minimumDistance: CGFloat) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var result = [points[0]]
        for point in points.dropFirst().dropLast() where point.distance(to: result[result.count - 1]) >= minimumDistance {
            result.append(point)
        }
        result.append(points[points.count - 1])
        return result
    }

    /// Bounding rectangle of a set of points.
    public static func boundingRect(of points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Maps `point` from `source` rect space into `target` rect space.
    public static func map(_ point: CGPoint, from source: CGRect, to target: CGRect) -> CGPoint {
        let sx = source.width > .ulpOfOne ? (point.x - source.minX) / source.width : 0
        let sy = source.height > .ulpOfOne ? (point.y - source.minY) / source.height : 0
        return CGPoint(x: target.minX + sx * target.width, y: target.minY + sy * target.height)
    }
}
