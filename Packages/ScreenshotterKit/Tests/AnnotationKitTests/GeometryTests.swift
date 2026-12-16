import CoreGraphics
import Testing

@testable import AnnotationKit

@Suite("Geometry")
struct GeometryTests {
    @Test func rectFromCornersIsNormalized() {
        let rect = CGRect(corner: CGPoint(x: 10, y: 20), corner: CGPoint(x: 2, y: 5))
        #expect(rect == CGRect(x: 2, y: 5, width: 8, height: 15))
    }

    @Test func pixelAlignmentRoundsToPixelGrid() {
        let rect = CGRect(x: 10.3, y: 4.74, width: 20.1, height: 9.9).pixelAligned(scale: 2)
        #expect(rect == CGRect(x: 10.5, y: 4.5, width: 20, height: 10))
        #expect(CGRect(x: 10.5, y: 4.5, width: 20, height: 10).pixelRect(scale: 2) == CGRect(x: 21, y: 9, width: 40, height: 20))
    }

    @Test func clampingKeepsSize() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(CGRect(x: 90, y: -10, width: 30, height: 30).clampedInside(bounds) == CGRect(x: 70, y: 0, width: 30, height: 30))
    }

    @Test func distanceToSegment() {
        let d = Geometry.distance(from: CGPoint(x: 5, y: 5), toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0))
        #expect(d == 5)
        let end = Geometry.distance(from: CGPoint(x: 13, y: 4), toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0))
        #expect(end == 5)
    }

    @Test func angleConstraintSnapsTo45Degrees() {
        let point = Geometry.constrainAngle(from: .zero, to: CGPoint(x: 10, y: 1))
        #expect(abs(point.y) < 0.0001)
        #expect(abs(point.x - hypot(10, 1)) < 0.0001)
        let diagonal = Geometry.constrainAngle(from: .zero, to: CGPoint(x: 10, y: 9))
        #expect(abs(diagonal.x - diagonal.y) < 0.0001)
    }

    @Test func squareCornerUsesLongestSide() {
        #expect(Geometry.squareCorner(anchor: .zero, point: CGPoint(x: -4, y: 10)) == CGPoint(x: -10, y: 10))
    }

    @Test func quadraticControlPassesThroughMidpoint() {
        let start = CGPoint(x: 0, y: 0), end = CGPoint(x: 100, y: 0), through = CGPoint(x: 50, y: 40)
        let control = Geometry.quadControl(start: start, end: end, through: through)
        let mid = Geometry.quadPoint(start, control, end, t: 0.5)
        #expect(abs(mid.x - through.x) < 0.0001 && abs(mid.y - through.y) < 0.0001)
    }

    @Test func simplifyKeepsEndpoints() {
        let points = (0...100).map { CGPoint(x: CGFloat($0) * 0.1, y: 0) }
        let simplified = Geometry.simplify(points, minimumDistance: 1)
        #expect(simplified.first == points.first)
        #expect(simplified.last == points.last)
        #expect(simplified.count < 15)
    }

    @Test func mapBetweenRects() {
        let mapped = Geometry.map(CGPoint(x: 5, y: 5), from: CGRect(x: 0, y: 0, width: 10, height: 10), to: CGRect(x: 100, y: 100, width: 20, height: 40))
        #expect(mapped == CGPoint(x: 110, y: 120))
    }
}

@Suite("RGBAColor")
struct ColorTests {
    @Test func hexParsing() {
        #expect(RGBAColor(hex: "#FF0000") == RGBAColor(red: 1, green: 0, blue: 0))
        #expect(RGBAColor(hex: "0f0")?.hexString == "#00FF00")
        #expect(RGBAColor(hex: "#00000080")?.alpha ?? 0 > 0.49)
        #expect(RGBAColor(hex: "zzz") == nil)
    }

    @Test func contrastingForeground() {
        #expect(RGBAColor.yellow.contrastingForeground == .black)
        #expect(RGBAColor.blue.contrastingForeground == .white)
    }

    @Test func componentsAreClamped() {
        let color = RGBAColor(red: 2, green: -1, blue: .nan, alpha: 5)
        #expect(color == RGBAColor(red: 1, green: 0, blue: 0, alpha: 1))
    }
}
