import Foundation
import Testing

import MWGraph

@Suite struct GraphProjectionTests {
    private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    @Test func flatPointAtNoTurnOrTiltIsTheIdentityAtScaleOne() {
        let camera = GraphCamera(turn: 0, tilt: 0, distance: 560)
        let projected = camera.project(GraphPoint(x: 120, y: -45))
        #expect(close(projected.x, 120) && close(projected.y, -45))
        #expect(close(projected.scale, 1))
        #expect(close(projected.z, 0))
    }

    @Test func aNearerPointIsLargerAndClearer() {
        let camera = GraphCamera.opening(width: 672)
        let near = camera.project(GraphPoint(x: 0, y: 0, z: 120))
        let far = camera.project(GraphPoint(x: 0, y: 0, z: -120))
        #expect(near.z > far.z)
        #expect(near.scale > far.scale)
        #expect(near.opacity > far.opacity)
    }

    @Test func opacityStaysWithinItsBounds() {
        let camera = GraphCamera.opening(width: 672)
        for z in stride(from: -2000.0, through: 500, by: 25) {
            let opacity = camera.project(GraphPoint(x: 30, y: -20, z: z)).opacity
            #expect(opacity >= 0.36 && opacity <= 1)
        }
        #expect(close(camera.project(GraphPoint(x: 0, y: 0, z: -5000)).opacity, GraphCamera.farOpacity))
        #expect(close(camera.project(GraphPoint(x: 0, y: 0, z: 500)).opacity, 1))
    }

    @Test func noDepthIsFlatWhateverTheTurn() {
        let camera = GraphCamera(turn: 0, tilt: 0, distance: 560, depth: 0)
        let projected = camera.project(GraphPoint(x: 40, y: 10, z: 200))
        #expect(close(projected.scale, 1) && close(projected.opacity, 1))
    }

    @Test func aQuarterTurnCarriesTheRightOfTheGraphAway() {
        let camera = GraphCamera(turn: .pi / 2, tilt: 0, distance: 560)
        let projected = camera.project(GraphPoint(x: 100, y: 0, z: 0))
        #expect(abs(projected.x) < 1e-9)
        #expect(close(projected.z, -100))
        #expect(projected.scale < 1)
    }

    @Test func theCameraOpensTurnedAndTiltedAtADistanceScaledWithTheCanvas() {
        let camera = GraphCamera.opening(width: 672)
        #expect(camera.turn == 0.5 && camera.tilt == 0.3 && camera.distance == 560 && camera.depth == 1)
        #expect(GraphCamera.opening(width: 336).distance == 280)
        #expect(GraphCamera.distance(width: 1344) == 1120)
    }

    @Test func dragTurnsAndTiltsAtTheDesignRates() {
        let camera = GraphCamera(turn: 0.5, tilt: 0.3, distance: 560).dragged(dx: 10, dy: 5)
        #expect(close(camera.turn, 0.5 + 10 * 0.008))
        #expect(close(camera.tilt, 0.3 - 5 * 0.006))
        #expect(camera.distance == 560)
        #expect(GraphCamera.turnPerPoint == 0.008 && GraphCamera.tiltPerPoint == 0.006)
    }

    @Test func tiltIsHeldWithinItsLimit() {
        let camera = GraphCamera(turn: 0, tilt: 0, distance: 560)
        #expect(close(camera.dragged(dx: 0, dy: -10_000).tilt, 1.1))
        #expect(close(camera.dragged(dx: 0, dy: 10_000).tilt, -1.1))
        #expect(GraphCamera.tiltLimit == 1.1)
    }
}
