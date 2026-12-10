import Foundation

/// A point as the camera sees it: `x` and `y` relative to the canvas origin, `z` towards the viewer
/// (draw in ascending `z`), the figure's scale and its opacity.
public struct ProjectedPoint: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let z: Double
    public let scale: Double
    public let opacity: Double
}

/// The 3D view's camera, as in the accepted mockup: a turn about the vertical axis, then a tilt about the
/// horizontal one, seen in perspective from `distance`. `depth` blends from flat (0) to full depth (1),
/// so a 2D ↔ 3D switch moves depth, turn and tilt together.
public struct GraphCamera: Sendable, Equatable {
    public static let referenceWidth = 672.0
    public static let referenceDistance = 560.0
    public static let openingTurn = 0.5
    public static let openingTilt = 0.3
    /// Radians a point of drag turns (across) and tilts (down) the graph.
    public static let turnPerPoint = 0.008
    public static let tiltPerPoint = 0.006
    public static let tiltLimit = 1.1
    /// The farthest figures fade to this; one at the centre's depth draws at `middleOpacity`.
    public static let farOpacity = 0.36
    static let middleOpacity = 0.68
    /// The depth over which opacity rises from `middleOpacity` to 1, at the reference distance.
    static let fadeDepth = 460.0

    public var turn: Double
    public var tilt: Double
    public var distance: Double
    public var depth: Double

    public init(turn: Double, tilt: Double, distance: Double, depth: Double = 1) {
        self.turn = turn
        self.tilt = tilt
        self.distance = distance
        self.depth = depth
    }

    /// The camera stands 560 pt from the centre of a 672-pt canvas, scaling with it.
    public static func distance(width: Double) -> Double {
        referenceDistance * width / referenceWidth
    }

    public static func opening(width: Double) -> GraphCamera {
        GraphCamera(turn: openingTurn, tilt: openingTilt, distance: distance(width: width))
    }

    /// A drag of `dx` points across turns the graph; `dy` points down tilts it back, within ±`tiltLimit`.
    public func dragged(dx: Double, dy: Double) -> GraphCamera {
        var camera = self
        camera.turn += dx * Self.turnPerPoint
        camera.tilt = min(Self.tiltLimit, max(-Self.tiltLimit, tilt - dy * Self.tiltPerPoint))
        return camera
    }

    public func project(_ point: GraphPoint) -> ProjectedPoint {
        let ct = cos(turn), st = sin(turn), cp = cos(tilt), sp = sin(tilt)
        let x = point.x * ct + point.z * st
        let turned = -point.x * st + point.z * ct
        let y = point.y * cp - turned * sp
        let z = point.y * sp + turned * cp
        // Guards keep a zero-width canvas, whose camera stands at 0, finite.
        let scale = 1 + depth * (distance / max(distance - z, 1) - 1)
        let fade = max(Self.fadeDepth * distance / Self.referenceDistance, 1)
        let far = min(1, max(Self.farOpacity, Self.middleOpacity + z / fade))
        return ProjectedPoint(x: x * scale, y: y * scale, z: z, scale: scale, opacity: 1 - depth * (1 - far))
    }
}
