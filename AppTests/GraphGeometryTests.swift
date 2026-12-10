import CoreGraphics
import Foundation
import MWGraph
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

    // MARK: 3D

    @Test func theFocusSphereIsStretchedAcrossAndFlattened() {
        let plain = GraphLayout.sphere(count: 7, radius: 104)
        let stretched = GraphGeometry.focusSphere(count: 7, radius: 104)
        #expect(stretched.count == 7)
        for (a, b) in zip(plain, stretched) {
            #expect(abs(b.x - a.x * 1.2) < 1e-9 && abs(b.y - a.y * 0.92) < 1e-9 && abs(b.z - a.z) < 1e-9)
        }
    }

    @Test func the3DSpaceScalesWithTheCanvasWidth() {
        let points = ["a": GraphPoint(x: 100, y: -50, z: 20)]
        let half = GraphGeometry.scaled(points, width: 336)
        #expect(half["a"] == GraphPoint(x: 50, y: -25, z: 10))
        #expect(GraphGeometry.scaled(points, width: 672)["a"] == points["a"])
    }

    /// A neighbour's label, 40 pt wide and 16 pt tall, beside a figure of radius 10 at (300, 200).
    private func label(from centre: CGPoint, three: Bool = false) -> CGPoint {
        GraphGeometry.neighbourLabel(
            at: CGPoint(x: 300, y: 200), radius: 10, centre: centre, width: 40, lineHeight: 16, three: three
        )
    }

    @Test func in2DANeighbourIsLabelledAwayFromTheCentre() {
        #expect(label(from: CGPoint(x: 200, y: 200)) == CGPoint(x: 319, y: 192))
        #expect(label(from: CGPoint(x: 400, y: 200)) == CGPoint(x: 241, y: 192))
        #expect(label(from: CGPoint(x: 300, y: 300)) == CGPoint(x: 280, y: 168))
        #expect(label(from: CGPoint(x: 300, y: 100)) == CGPoint(x: 280, y: 216))
    }

    @Test func in3DANeighbourIsLabelledUnderItsFigure() {
        for centre in [CGPoint(x: 200, y: 200), CGPoint(x: 400, y: 200), CGPoint(x: 300, y: 300)] {
            #expect(label(from: centre, three: true) == CGPoint(x: 280, y: 216))
        }
    }

    // MARK: Motion

    private func picture(_ names: [String], three: Bool, width: Double = 672) -> GraphPicture {
        let nodes = names.map { GraphNode(id: $0, kind: .person, name: $0, meetings: 3, latest: .distantPast) }
        return GraphPicture(
            target: GraphScene.Target(
                nodes: nodes.map { GraphScene.Placement(id: $0.id, point: GraphPoint(x: 0, y: 0)) }, links: [],
                origin: GraphPoint(x: width / 2, y: 200), orbit: 0,
                camera: GraphScene.camera(three: three, width: width), focus: false
            ),
            looks: Dictionary(uniqueKeysWithValues: nodes.map {
                ($0.id, GraphPicture.Look(node: $0, radius: 9, role: .whole(strong: true)))
            })
        )
    }

    @Test func theSameNodesOnANewSizeMoveAtOnce() {
        let old = picture(["a", "b"], three: false), new = picture(["a", "b"], three: false, width: 500)
        #expect(GraphPicture.motion(from: old, to: new, showing: old.target) == .none)
    }

    @Test func aSwitchBetween2DAnd3DGlides() {
        let flat = picture(["a", "b"], three: false), deep = picture(["a", "b"], three: true)
        #expect(GraphPicture.motion(from: flat, to: deep, showing: flat.target) == .change)
        #expect(GraphPicture.motion(from: deep, to: flat, showing: deep.target) == .change)
    }

    @Test func otherNodesGlide() {
        let old = picture(["a", "b"], three: true), new = picture(["a", "c"], three: true)
        #expect(GraphPicture.motion(from: old, to: new, showing: old.target) == .change)
    }

    @Test func aReturnFindsTheSceneAsItWasLeft() {
        let shown = picture(["a", "b"], three: true)
        #expect(GraphPicture.motion(from: nil, to: shown, showing: shown.target) == .none)
        #expect(GraphPicture.motion(from: nil, to: shown, showing: .empty) == .change)
    }

    @Test func aReturnIn3DKeepsTheTurnTheGraphWasLeftAt() {
        let shown = picture(["a", "b"], three: true)
        var turned = shown.target
        turned.camera = turned.camera.dragged(dx: 120, dy: -40)
        #expect(GraphPicture.motion(from: nil, to: shown, showing: turned) == .none)
        var flat = picture(["a", "b"], three: false).target
        flat.camera.turn = 1
        #expect(GraphPicture.motion(from: nil, to: picture(["a", "b"], three: false), showing: flat) == .change)
    }
}

