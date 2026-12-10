import Foundation
import MWGraph
import Testing
@testable import MiniWhisper

/// The graph's motion on explicit times: the opening, a change of view, 2D ↔ 3D, the turn and Reduce
/// Motion (design §5 Control flow › A change of view, Motion; R12, R35, R36).
@Suite struct GraphSceneTests {
    private typealias Placement = GraphScene.Placement

    /// When the change under test starts.
    private let t0: TimeInterval = 100
    private let width = 672.0

    private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool {
        abs(a - b) <= tolerance
    }

    private func target(
        _ placements: [Placement],
        links: [GraphLink] = [],
        three: Bool = false,
        focus: Bool = false,
        orbit: Double = 0
    ) -> GraphScene.Target {
        GraphScene.Target(
            nodes: placements,
            links: links,
            origin: GraphPoint(x: 336, y: 209),
            orbit: orbit,
            camera: GraphScene.camera(three: three, width: width),
            focus: focus
        )
    }

    private let a = Placement(id: "a", point: GraphPoint(x: 100, y: 0))
    private let b = Placement(id: "b", point: GraphPoint(x: 0, y: -50))
    private let c = Placement(id: "c", point: GraphPoint(x: -40, y: 20))

    private func node(_ id: String, in frame: GraphScene.Frame) -> GraphScene.Frame.Node? {
        frame.nodes.first { $0.id == id }
    }

    /// A scene resting on `placements`, shown without motion.
    private func resting(_ placements: [Placement], three: Bool = false, reduceMotion: Bool = false) -> GraphScene {
        var scene = GraphScene(reduceMotion: reduceMotion)
        scene.show(target(placements, three: three), at: 0, motion: .none)
        return scene
    }

    // MARK: Constants and curves

    @Test func motionMatchesTheDesign() {
        #expect(GraphMotion.openingFigure == 0.52)
        #expect(GraphMotion.openingStagger == 0.018)
        #expect(GraphMotion.openingLength == 0.9)
        #expect(GraphMotion.openingFrom == 0.3)
        #expect(GraphMotion.openingLinks == 0.55)
        #expect(GraphMotion.change == 0.5)
        #expect(GraphMotion.dimensions == 0.7)
        #expect(GraphMotion.focusList == 0.3)
        #expect(GraphMotion.turn == 50)
    }

    @Test func theCurvesEaseOut() {
        #expect(GraphMotion.easeOutCubic(0) == 0)
        #expect(GraphMotion.easeOutCubic(1) == 1)
        #expect(near(GraphMotion.easeOutCubic(0.5), 0.875))
        #expect(GraphMotion.easeOutQuartic(0) == 0)
        #expect(GraphMotion.easeOutQuartic(1) == 1)
        #expect(near(GraphMotion.easeOutQuartic(0.5), 0.9375))
    }

    @Test func the2DCameraIsFlatAndThe3DCameraOpens() {
        let flat = GraphScene.camera(three: false, width: 336)
        #expect(flat == GraphCamera(turn: 0, tilt: 0, distance: 280, depth: 0))
        #expect(GraphScene.camera(three: true, width: 336) == GraphCamera.opening(width: 336))
    }

    // MARK: The opening

    @Test func onOpeningEachFigureFadesInAndGlidesFrom30PercentOfItsDistance() throws {
        var scene = GraphScene()
        scene.show(target([a, b, c]), at: t0, motion: .opening)

        let start = scene.frame(at: t0)
        let first = try #require(node("a", in: start))
        #expect(near(first.x, 336 + 30) && near(first.y, 209))
        #expect(first.opacity == 0)

        let mid = try #require(node("a", in: scene.frame(at: t0 + 0.26)))
        let eased = GraphMotion.easeOutCubic(0.5)
        #expect(near(mid.x, 336 + 30 + 70 * eased))
        #expect(near(mid.opacity, eased))

        let done = try #require(node("a", in: scene.frame(at: t0 + 0.52)))
        #expect(near(done.x, 436) && done.opacity == 1)
    }

    @Test func openingFiguresStart18msApartByRank() throws {
        var scene = GraphScene()
        scene.show(target([a, b, c]), at: t0, motion: .opening)

        // The third figure has not moved at 36 ms and lands at 36 + 520 ms.
        let waiting = try #require(node("c", in: scene.frame(at: t0 + 0.036)))
        #expect(near(waiting.x, 336 - 12) && waiting.opacity == 0)
        let moving = try #require(node("c", in: scene.frame(at: t0 + 0.037)))
        #expect(moving.opacity > 0)
        let landed = try #require(node("c", in: scene.frame(at: t0 + 0.556)))
        #expect(near(landed.x, 296) && landed.opacity == 1)
        #expect(try #require(node("c", in: scene.frame(at: t0 + 0.555))).opacity < 1)
    }

    @Test func openingLinksFadeInOverTheLast55PercentOf900ms() throws {
        let link = GraphLink(a: "a", b: "b", meetings: 2)
        var scene = GraphScene()
        scene.show(target([a, b], links: [link]), at: t0, motion: .opening)

        #expect(near(try #require(scene.frame(at: t0 + 0.405).links.first).opacity, 0))
        let half = try #require(scene.frame(at: t0 + 0.405 + 0.2475).links.first)
        #expect(near(half.opacity, 0.5))
        #expect(half.link == link)
        #expect(try #require(scene.frame(at: t0 + 0.9).links.first).opacity == 1)
        #expect(scene.isAnimating(at: t0 + 0.89))
        #expect(!scene.isAnimating(at: t0 + 0.9))
    }

    @Test func aLongOpeningRunsUntilItsLastFigureLands() {
        let many = (0..<30).map { Placement(id: "n\($0)", point: GraphPoint(x: Double($0), y: 0)) }
        var scene = GraphScene()
        scene.show(target(many), at: t0, motion: .opening)

        let last = 0.52 + 29 * 0.018
        #expect(scene.isAnimating(at: t0 + last - 0.001))
        #expect(!scene.isAnimating(at: t0 + last))
    }

    // MARK: A change of view

    @Test func aChangeGlidesStayingNodesOver500msEaseOutQuartic() throws {
        var scene = resting([a, b])
        let moved = Placement(id: "a", point: GraphPoint(x: 200, y: 40))
        scene.show(target([moved, b]), at: t0, motion: .change)

        let quarter = try #require(node("a", in: scene.frame(at: t0 + 0.25)))
        let eased = GraphMotion.easeOutQuartic(0.5)
        #expect(near(quarter.x, 336 + 100 + 100 * eased))
        #expect(near(quarter.y, 209 + 40 * eased))
        #expect(quarter.opacity == 1)
        #expect(scene.isAnimating(at: t0 + 0.49))
        #expect(!scene.isAnimating(at: t0 + 0.5))
        let end = try #require(node("a", in: scene.frame(at: t0 + 0.5)))
        #expect(near(end.x, 536) && near(end.y, 249))
    }

    @Test func newNodesFadeInInPlaceInTheWholeViewAndFromTheCentreInFocus() throws {
        var whole = resting([a])
        whole.show(target([a, b]), at: t0, motion: .change)
        let inPlace = try #require(node("b", in: whole.frame(at: t0)))
        #expect(near(inPlace.x, 336) && near(inPlace.y, 159) && inPlace.opacity == 0)
        #expect(near(try #require(node("b", in: whole.frame(at: t0 + 0.25))).opacity, GraphMotion.easeOutQuartic(0.5)))

        var focus = resting([a])
        focus.show(target([a, b], focus: true), at: t0, motion: .change)
        let fromCentre = try #require(node("b", in: focus.frame(at: t0)))
        #expect(near(fromCentre.x, 336) && near(fromCentre.y, 209) && fromCentre.opacity == 0)
        let arrived = try #require(node("b", in: focus.frame(at: t0 + 0.5)))
        #expect(near(arrived.y, 159) && arrived.opacity == 1)
    }

    @Test func leavingNodesFadeOutWhereTheyAreAndThenGo() throws {
        let link = GraphLink(a: "a", b: "b", meetings: 1)
        var scene = GraphScene()
        scene.show(target([a, b], links: [link]), at: 0, motion: .none)
        scene.show(target([a]), at: t0, motion: .change)

        let fading = try #require(node("b", in: scene.frame(at: t0 + 0.25)))
        #expect(near(fading.x, 336) && near(fading.y, 159))
        #expect(near(fading.opacity, 1 - GraphMotion.easeOutQuartic(0.5)))
        #expect(near(try #require(scene.frame(at: t0 + 0.25).links.first).opacity, 1 - GraphMotion.easeOutQuartic(0.5)))

        let after = scene.frame(at: t0 + 0.5)
        #expect(node("b", in: after) == nil)
        #expect(after.links.isEmpty)
    }

    @Test func aChangeMidTransitionStartsFromWhereTheNodeIs() throws {
        var scene = resting([a])
        scene.show(target([Placement(id: "a", point: GraphPoint(x: 300, y: 0))]), at: t0, motion: .change)
        let there = try #require(node("a", in: scene.frame(at: t0 + 0.1)))

        scene.show(target([Placement(id: "a", point: GraphPoint(x: -100, y: 0))]), at: t0 + 0.1, motion: .change)
        let now = try #require(node("a", in: scene.frame(at: t0 + 0.1)))
        #expect(near(now.x, there.x))
        #expect(near(try #require(node("a", in: scene.frame(at: t0 + 0.6))).x, 236))
    }

    @Test func noMotionPlacesEverythingAtOnce() throws {
        var scene = resting([a])
        scene.show(target([Placement(id: "a", point: GraphPoint(x: -10, y: 0)), b]), at: t0, motion: .none)

        let frame = scene.frame(at: t0)
        #expect(near(try #require(node("a", in: frame)).x, 326))
        #expect(try #require(node("b", in: frame)).opacity == 1)
        #expect(!scene.isAnimating(at: t0))
    }

    @Test func theOrbitFadesInAroundTheCentre() {
        var scene = resting([a])
        scene.show(target([a], focus: true, orbit: 104), at: t0, motion: .change)

        let start = scene.frame(at: t0).orbit
        #expect(start.radius == 104 && start.opacity == 0)
        #expect(near(start.x, 336) && near(start.y, 209))
        #expect(scene.frame(at: t0 + 0.5).orbit.opacity == 1)

        scene.show(target([a]), at: t0 + 1, motion: .change)
        let leaving = scene.frame(at: t0 + 1.25).orbit
        #expect(leaving.radius == 104)
        #expect(near(leaving.opacity, 1 - GraphMotion.easeOutQuartic(0.5)))
    }

    // MARK: 2D ↔ 3D

    @Test func switchingTo3DMovesDepthTurnAndTiltTogetherOver700ms() {
        var scene = resting([a])
        scene.show(target([a], three: true), at: t0, motion: .change)

        #expect(scene.frame(at: t0).camera == GraphScene.camera(three: false, width: width))
        let half = scene.frame(at: t0 + 0.35).camera
        let eased = GraphMotion.easeOutQuartic(0.5)
        #expect(near(half.depth, eased))
        #expect(near(half.turn, GraphCamera.openingTurn * eased))
        #expect(near(half.tilt, GraphCamera.openingTilt * eased))
        #expect(scene.frame(at: t0 + 0.7).camera == GraphCamera.opening(width: width))
        #expect(scene.frame(at: t0 + 0.7).depth == 1)
        #expect(scene.isAnimating(at: t0 + 0.69))
    }

    @Test func switchingTo2DUnwindsTheShorterWay() {
        var scene = resting([a], three: true)
        scene.drag(dx: 500, dy: 0, at: 1)
        let turned = scene.frame(at: 1).camera.turn
        #expect(near(turned, 0.5 + 4))

        scene.show(target([a]), at: t0, motion: .change)
        // 4.5 rad unwinds through 2π to 0, not back through 4.5.
        let start = scene.frame(at: t0).camera.turn
        #expect(near(start, 4.5 - 2 * .pi))
        let end = scene.frame(at: t0 + 0.7).camera
        #expect(end == GraphScene.camera(three: false, width: width))
    }

    @Test func aChangeIn3DKeepsTheTurnAndTiltTheUserLeft() {
        var scene = resting([a], three: true)
        scene.drag(dx: 50, dy: -50, at: 1)
        let dragged = scene.frame(at: 1).camera

        scene.show(target([a, b], three: true), at: t0, motion: .change)
        #expect(scene.frame(at: t0 + 0.5).camera == dragged)
        #expect(!scene.isAnimating(at: t0 + 0.5))
    }

    @Test func nodesInDepthDrawFarthestFirst() {
        let near3D = Placement(id: "near", point: GraphPoint(x: 0, y: 0, z: 100))
        let far3D = Placement(id: "far", point: GraphPoint(x: 0, y: 0, z: -100))
        let scene = resting([near3D, far3D], three: true)

        let frame = scene.frame(at: 1)
        #expect(frame.nodes.map(\.id) == ["far", "near"])
        #expect(frame.nodes[0].scale < frame.nodes[1].scale)
        #expect(frame.nodes[0].opacity < frame.nodes[1].opacity)
    }

    // MARK: The turn

    @Test func a3DOpeningTurnsOnceAfterItHasPlayedAndRests() {
        var scene = GraphScene()
        scene.show(target([a], three: true), at: t0, motion: .opening)
        let landed = t0 + GraphMotion.openingLength

        #expect(scene.frame(at: landed).camera.turn == GraphCamera.openingTurn)
        #expect(near(scene.frame(at: landed + 25).camera.turn, GraphCamera.openingTurn + .pi))
        #expect(scene.isAnimating(at: landed + 49.9))
        #expect(near(scene.frame(at: landed + 50).camera.turn, GraphCamera.openingTurn + 2 * .pi))
        #expect(near(scene.frame(at: landed + 80).camera.turn, GraphCamera.openingTurn + 2 * .pi))
        #expect(!scene.isAnimating(at: landed + 50))
    }

    @Test func theTurnPausesWhileHovered() {
        var scene = GraphScene()
        scene.show(target([a], three: true), at: t0, motion: .opening)
        let landed = t0 + GraphMotion.openingLength

        scene.hover(true, at: landed + 10)
        #expect(!scene.isAnimating(at: landed + 20))
        let paused = scene.frame(at: landed + 30).camera.turn
        #expect(near(paused, GraphCamera.openingTurn + 2 * .pi * 10 / 50))

        scene.hover(false, at: landed + 30)
        #expect(scene.isAnimating(at: landed + 30))
        #expect(near(scene.frame(at: landed + 50).camera.turn, GraphCamera.openingTurn + 2 * .pi * 30 / 50))
        #expect(scene.isAnimating(at: landed + 69.9))
        #expect(!scene.isAnimating(at: landed + 70))
    }

    @Test func aReturnOrA2DOpeningDoesNotTurn() {
        let returned = resting([a], three: true)
        #expect(!returned.isAnimating(at: 1))
        #expect(returned.frame(at: 60).camera.turn == GraphCamera.openingTurn)

        var flat = GraphScene()
        flat.show(target([a]), at: t0, motion: .opening)
        #expect(!flat.isAnimating(at: t0 + 0.9))
        #expect(flat.frame(at: t0 + 30).camera.turn == 0)
    }

    @Test func aSwitchTo3DTurnsOnceItHasLanded() {
        var scene = resting([a])
        scene.show(target([a], three: true), at: t0, motion: .change)
        let landed = t0 + GraphMotion.dimensions

        #expect(near(scene.frame(at: landed + 12.5).camera.turn, GraphCamera.openingTurn + .pi / 2))
        #expect(!scene.isAnimating(at: landed + 50))
    }

    @Test func aDragStopsTheTurnAndItsEndStartsAnother() {
        var scene = GraphScene()
        scene.show(target([a], three: true), at: t0, motion: .opening)
        let landed = t0 + GraphMotion.openingLength

        scene.drag(dx: 10, dy: 0, at: landed + 25)
        let held = scene.frame(at: landed + 25).camera.turn
        #expect(near(held, GraphCamera.openingTurn + .pi + 10 * GraphCamera.turnPerPoint))
        #expect(!scene.isAnimating(at: landed + 30))
        #expect(scene.frame(at: landed + 30).camera.turn == held)

        scene.dragEnded(at: landed + 40)
        #expect(near(scene.frame(at: landed + 65).camera.turn, held + .pi))
        #expect(scene.isAnimating(at: landed + 89.9))
        #expect(!scene.isAnimating(at: landed + 90))
    }

    @Test func aDragTiltsWithinTheLimit() {
        var scene = resting([a], three: true)
        scene.drag(dx: 0, dy: -1000, at: 1)
        #expect(scene.frame(at: 1).camera.tilt == GraphCamera.tiltLimit)
    }

    @Test func aDragIn2DDoesNothing() {
        var scene = resting([a])
        scene.drag(dx: 100, dy: 100, at: 1)
        scene.dragEnded(at: 2)
        #expect(scene.frame(at: 3).camera == GraphScene.camera(three: false, width: width))
        #expect(!scene.isAnimating(at: 3))
    }

    @Test func aChangeIn3DHoldsTheTurnUntilItHasPlayed() {
        var scene = GraphScene()
        scene.show(target([a], three: true), at: t0, motion: .opening)
        let landed = t0 + GraphMotion.openingLength

        scene.show(target([a, b], three: true), at: landed + 10, motion: .change)
        let turned = GraphCamera.openingTurn + 2 * .pi * 10 / 50
        #expect(near(scene.frame(at: landed + 10.25).camera.turn, turned))
        #expect(near(scene.frame(at: landed + 10.5 + 5).camera.turn, turned + 2 * .pi * 5 / 50))
        #expect(!scene.isAnimating(at: landed + 10.5 + 40))
    }

    // MARK: Reduce Motion

    @Test func reduceMotionShowsEverythingInPlace() throws {
        let link = GraphLink(a: "a", b: "b", meetings: 1)
        var scene = GraphScene(reduceMotion: true)
        scene.show(target([a, b], links: [link]), at: t0, motion: .opening)

        let frame = scene.frame(at: t0)
        #expect(near(try #require(node("a", in: frame)).x, 436))
        #expect(frame.nodes.allSatisfy { $0.opacity == 1 })
        #expect(frame.links.first?.opacity == 1)
        #expect(!scene.isAnimating(at: t0))

        scene.show(target([a], three: true), at: t0 + 1, motion: .change)
        #expect(scene.frame(at: t0 + 1).camera == GraphCamera.opening(width: width))
        #expect(node("b", in: scene.frame(at: t0 + 1)) == nil)
        #expect(!scene.isAnimating(at: t0 + 1))
    }

    @Test func reduceMotionNeverTurns() {
        var scene = GraphScene(reduceMotion: true)
        scene.show(target([a], three: true), at: t0, motion: .opening)
        #expect(!scene.isAnimating(at: t0 + 10))

        scene.drag(dx: 10, dy: 0, at: t0 + 20)
        scene.dragEnded(at: t0 + 21)
        #expect(!scene.isAnimating(at: t0 + 22))
        #expect(near(scene.frame(at: t0 + 40).camera.turn, GraphCamera.openingTurn + 10 * GraphCamera.turnPerPoint))
    }

    @Test func turningReduceMotionOnStopsATurnWhereItIs() {
        var scene = GraphScene()
        scene.show(target([a], three: true), at: t0, motion: .opening)
        let landed = t0 + GraphMotion.openingLength

        scene.setReduceMotion(true, at: landed + 25)
        #expect(!scene.isAnimating(at: landed + 25))
        #expect(near(scene.frame(at: landed + 40).camera.turn, GraphCamera.openingTurn + .pi))
    }

    // MARK: At rest

    @Test func nothingAnimatesAtRest() {
        #expect(!GraphScene().isAnimating(at: 0))
        #expect(GraphScene().frame(at: 0).nodes.isEmpty)

        var scene = GraphScene()
        scene.show(target([a, b]), at: t0, motion: .opening)
        #expect(scene.isAnimating(at: t0))
        #expect(!scene.isAnimating(at: t0 + 5))
    }
}
