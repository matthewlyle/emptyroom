import CoreGraphics
import Testing
@testable import EmptyRoomKit

struct ToneCurveTests {
    @Test func identityBuildsNoTable() {
        #expect(CurveTable.build(curves: Array(repeating: PointCurve(), count: 4)) == nil)
    }

    @Test func curveRoundTripsThroughSettings() {
        var c = PointCurve()
        c.insert(CGPoint(x: 64, y: 40))
        #expect(PointCurve(c.jsonValue) == c)
        #expect(PointCurve().jsonValue == nil)
        #expect(PointCurve(.string("junk")) == PointCurve())
    }

    @Test func editsKeepEndsAndOrder() {
        var c = PointCurve()
        #expect(c.insert(CGPoint(x: 128, y: 128)) == 1)
        #expect(c.insert(CGPoint(x: 129, y: 128)) == nil)
        c.move(1, to: CGPoint(x: 400, y: -20))
        #expect(c.points[1] == CGPoint(x: 253, y: 0))
        c.move(0, to: CGPoint(x: 50, y: 30))
        #expect(c.points[0] == CGPoint(x: 0, y: 30))
        c.remove(0); c.remove(2)
        #expect(c.points.count == 3)
        c.remove(1)
        #expect(c.points.count == 2)
    }

    @Test func tableFollowsPoints() throws {
        let master = PointCurve(points: [CGPoint(x: 0, y: 0), CGPoint(x: 128, y: 192), CGPoint(x: 255, y: 255)])
        let table = try #require(CurveTable.build(curves: [master] + Array(repeating: PointCurve(), count: 3)))
        let mid = CurveTable.size / 2
        #expect(abs(Double(table[mid * 4]) - 0.75) < 0.01)
        #expect(table[0] == 0 && table[(CurveTable.size - 1) * 4] == 1)
    }
}
