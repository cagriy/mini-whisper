import CoreGraphics
import Testing
@testable import MiniWhisper

/// Where a tap lands on the graph and where a link ends (design §5 Control flow › Clicks; Interfaces ›
/// Graph page, Links and the departures from the mockup).
@Suite struct GraphGeometryTests {
    private func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1e-9 }

    @Test func aFigureIsReachedWithin20PtOrJustBeyondItsSize() {
        #expect(GraphGeometry.reach(radius: 7) == 20)
        #expect(near(GraphGeometry.reach(radius: 14), 22.1))
        #expect(near(GraphGeometry.reach(radius: 16), 24.4))
    }

    @Test func aTapFindsTheNearestFigureWithinItsReach() {
        let figures = [
            GraphGeometry.Figure(id: "a", centre: CGPoint(x: 0, y: 0), radius: 7),
            GraphGeometry.Figure(id: "b", centre: CGPoint(x: 30, y: 0), radius: 14),
        ]
        #expect(GraphGeometry.hit(CGPoint(x: 14, y: 0), among: figures) == "a")
        #expect(GraphGeometry.hit(CGPoint(x: 16, y: 0), among: figures) == "b")
        #expect(GraphGeometry.hit(CGPoint(x: 0, y: 20), among: figures) == "a")
        #expect(GraphGeometry.hit(CGPoint(x: 0, y: 20.5), among: figures) == nil)
        #expect(GraphGeometry.hit(CGPoint(x: 30, y: -22), among: figures) == "b")
        #expect(GraphGeometry.hit(CGPoint(x: 100, y: 100), among: figures) == nil)
        #expect(GraphGeometry.hit(.zero, among: []) == nil)
    }

    @Test func aMovementOf4PtIsADrag() {
        #expect(!GraphGeometry.isDrag(CGSize(width: 3.9, height: 0)))
        #expect(GraphGeometry.isDrag(CGSize(width: 0, height: -4)))
        #expect(GraphGeometry.isDrag(CGSize(width: 3, height: 3)))
        #expect(!GraphGeometry.isDrag(.zero))
    }

    @Test func aLinkEnds3PtShortOfEachFigure() throws {
        // Half the drawn size, 2.15 r / 2, then 3 pt.
        let ends = try #require(GraphGeometry.linkEnds(
            from: CGPoint(x: 0, y: 0), radius: 10, to: CGPoint(x: 100, y: 0), radius: 8
        ))
        #expect(near(ends.start.x, 13.75) && near(ends.start.y, 0))
        #expect(near(ends.end.x, 100 - 11.6) && near(ends.end.y, 0))

        let diagonal = try #require(GraphGeometry.linkEnds(
            from: CGPoint(x: 0, y: 0), radius: 10, to: CGPoint(x: 30, y: 40), radius: 10
        ))
        #expect(near(diagonal.start.x, 13.75 * 0.6) && near(diagonal.start.y, 13.75 * 0.8))
        #expect(near(diagonal.end.x, 30 - 13.75 * 0.6) && near(diagonal.end.y, 40 - 13.75 * 0.8))
    }

    @Test func figuresTooCloseDrawNoLink() {
        #expect(GraphGeometry.linkEnds(from: .zero, radius: 10, to: CGPoint(x: 27.5, y: 0), radius: 10) == nil)
        #expect(GraphGeometry.linkEnds(from: .zero, radius: 10, to: .zero, radius: 10) == nil)
    }
}
