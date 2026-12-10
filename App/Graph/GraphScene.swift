import Foundation
import MWGraph

/// What the People and topics canvas draws, at any time: each node's point, scale and opacity through
/// the opening, a change of view and the 2D ↔ 3D switch, and the 3D graph's one turn (design §5
/// Control flow › A change of view, Motion).
///
/// A pure value with no clock (plan decision 11): every call takes the time, in seconds on any steady
/// scale. The canvas passes its timeline's date and reports hover and drag as they happen; the turn
/// counts only the time it is not paused.
struct GraphScene: Sendable {
    /// A node's resting point, relative to the target's origin.
    struct Placement: Equatable, Sendable {
        var id: String
        var point: GraphPoint
    }

    /// Where the graph rests once a change has played.
    struct Target: Equatable, Sendable {
        /// In rank order: the opening staggers by it.
        var nodes: [Placement]
        var links: [GraphLink]
        /// The canvas point the graph's centre is drawn at.
        var origin: GraphPoint
        /// The focus view's orbit radius in 2D; 0 draws none.
        var orbit: Double
        /// `GraphScene.camera(three:width:)`. In 3D a change keeps the turn and tilt the graph has.
        var camera: GraphCamera
        /// New nodes come out of the centre, not in place.
        var focus: Bool

        var three: Bool { camera.depth > 0 }

        static let empty = Target(
            nodes: [], links: [], origin: GraphPoint(x: 0, y: 0), orbit: 0,
            camera: GraphScene.camera(three: false, width: 0), focus: false
        )
    }

    enum Motion: Sendable {
        /// Everything in place at once: a return, a new canvas size.
        case none
        /// An opening that is not a return.
        case opening
        /// A new cut, focus, kinds, range or 2D/3D.
        case change
    }

    /// One picture.
    struct Frame: Equatable, Sendable {
        struct Node: Equatable, Sendable {
            let id: String
            /// On the canvas.
            let x: Double
            let y: Double
            /// Towards the viewer; `nodes` is in ascending `z`, the order to draw in.
            let z: Double
            let scale: Double
            let opacity: Double
        }

        struct Link: Equatable, Sendable {
            let link: GraphLink
            let opacity: Double
        }

        struct Orbit: Equatable, Sendable {
            let x: Double
            let y: Double
            let radius: Double
            let opacity: Double
        }

        var nodes: [Node]
        /// Only links whose two nodes are drawn.
        var links: [Link]
        /// With the turn so far.
        var camera: GraphCamera
        var orbit: Orbit

        /// 0 flat … 1 full depth: how far the soft tone is set back.
        var depth: Double { camera.depth }
    }

    /// The camera a 2D or a 3D target rests at on a canvas `width` wide.
    static func camera(three: Bool, width: Double) -> GraphCamera {
        three
            ? .opening(width: width)
            : GraphCamera(turn: 0, tilt: 0, distance: GraphCamera.distance(width: width), depth: 0)
    }

    private(set) var reduceMotion: Bool
    private(set) var target = Target.empty

    private var nodes: [Track] = []
    private var links: [LinkTrack] = []
    private var fromCamera = Target.empty.camera
    private var fromOrigin = GraphPoint(x: 0, y: 0)
    private var orbit = (from: Ring(radius: 0, opacity: 0), to: Ring(radius: 0, opacity: 0))
    private var start: TimeInterval = 0
    /// Of the camera, the origin, the orbit and every node but the opening's.
    private var duration: TimeInterval = 0
    /// Until the last node has landed.
    private var length: TimeInterval = 0
    private var opening = false
    private var turn: Turn?
    private var hovering = false

    init(reduceMotion: Bool = false) {
        self.reduceMotion = reduceMotion
    }

    /// Moves the graph towards `next` from wherever it is at `time`.
    mutating func show(_ next: Target, at time: TimeInterval, motion: Motion) {
        let wasThree = target.three
        if wasThree, !next.three { endTurn(at: time) }
        let now = state(at: time)
        var next = next
        var from = baseCamera(at: time)
        if wasThree, next.three {
            next.camera.turn = target.camera.turn
            next.camera.tilt = target.camera.tilt
        } else if wasThree {
            // Unwind the shorter way.
            from.turn = atan2(sin(from.turn), cos(from.turn))
        }

        opening = motion == .opening && !reduceMotion
        if motion == .none || reduceMotion {
            duration = 0
        } else if opening {
            duration = GraphMotion.openingLength
        } else {
            duration = wasThree != next.three ? GraphMotion.dimensions : GraphMotion.change
        }
        let figures = opening
            ? GraphMotion.openingFigure + Double(max(next.nodes.count - 1, 0)) * GraphMotion.openingStagger
            : 0
        length = max(duration, figures)
        start = time

        nodes = next.nodes.enumerated().map { rank, placement in
            if opening {
                return Track(
                    id: placement.id, from: scaled(placement.point, GraphMotion.openingFrom), to: placement.point,
                    fromOpacity: 0, toOpacity: 1, delay: Double(rank) * GraphMotion.openingStagger
                )
            }
            if let current = now.nodes[placement.id] {
                return Track(id: placement.id, from: current.point, to: placement.point, fromOpacity: current.opacity, toOpacity: 1)
            }
            let entrance = next.focus ? GraphPoint(x: 0, y: 0) : placement.point
            return Track(id: placement.id, from: entrance, to: placement.point, fromOpacity: 0, toOpacity: 1)
        }
        let staying = Set(next.nodes.map(\.id))
        if !opening {
            nodes += now.order.filter { !staying.contains($0) }.compactMap { id in
                now.nodes[id].map { Track(id: id, from: $0.point, to: $0.point, fromOpacity: $0.opacity, toOpacity: 0) }
            }
        }

        links = next.links.map { LinkTrack(link: $0, from: opening ? 0 : now.links[Self.key($0)]?.opacity ?? 0, to: 1) }
        if !opening {
            let kept = Set(next.links.map(Self.key))
            links += now.linkOrder.filter { !kept.contains(Self.key($0)) }.compactMap { link in
                now.links[Self.key(link)].map { LinkTrack(link: link, from: $0.opacity, to: 0) }
            }
        }

        fromCamera = opening ? next.camera : from
        fromOrigin = opening ? next.origin : now.origin
        let ring = opening ? Ring(radius: next.orbit, opacity: 0) : now.orbit
        orbit.from = ring.opacity > 0 ? ring : Ring(radius: next.orbit > 0 ? next.orbit : ring.radius, opacity: 0)
        orbit.to = next.orbit > 0 ? Ring(radius: next.orbit, opacity: 1) : Ring(radius: orbit.from.radius, opacity: 0)

        let switchedTo3D = motion == .change && !wasThree && next.three
        if !next.three || opening {
            turn = nil
        } else if var held = turn {
            // A change in 3D holds the turn until it has played.
            held.pause(at: time)
            if !hovering { held.since = end(with: time) }
            turn = held
        }
        if !reduceMotion, next.three, opening || switchedTo3D {
            turn = Turn(since: hovering ? nil : end(with: time))
        }
        target = next
    }

    func frame(at time: TimeInterval) -> Frame {
        var camera = baseCamera(at: time)
        if let turn { camera.turn += turn.angle(at: time) }
        let origin = mix(fromOrigin, target.origin, progress(at: time))

        var drawn: [(rank: Int, node: Frame.Node)] = []
        var shown: [String: Double] = [:]
        for (rank, track) in nodes.enumerated() {
            let (point, opacity) = state(of: track, at: time)
            if track.toOpacity == 0, opacity == 0 { continue }
            let projected = camera.project(point)
            let node = Frame.Node(
                id: track.id, x: origin.x + projected.x, y: origin.y + projected.y, z: projected.z,
                scale: projected.scale, opacity: opacity * projected.opacity
            )
            shown[track.id] = node.opacity
            drawn.append((rank, node))
        }
        drawn.sort { ($0.node.z, $0.rank) < ($1.node.z, $1.rank) }

        let linkProgress = linkProgress(at: time)
        let links = self.links.compactMap { track -> Frame.Link? in
            let own = mix(track.from, track.to, linkProgress)
            guard let a = shown[track.link.a], let b = shown[track.link.b], track.to > 0 || own > 0 else { return nil }
            return Frame.Link(link: track.link, opacity: min(own, a, b))
        }

        let ring = orbitRing(at: time)
        return Frame(
            nodes: drawn.map(\.node), links: links, camera: camera,
            orbit: Frame.Orbit(x: origin.x, y: origin.y, radius: ring.radius, opacity: ring.opacity)
        )
    }

    /// False at rest, so the canvas's timeline can pause.
    func isAnimating(at time: TimeInterval) -> Bool {
        time < start + length - Self.epsilon || turn?.runs(at: time) == true
    }

    /// The pointer over a node pauses the turn; leaving it resumes the turn once any change has played.
    mutating func hover(_ hovering: Bool, at time: TimeInterval) {
        guard hovering != self.hovering else { return }
        self.hovering = hovering
        guard var held = turn else { return }
        if hovering {
            held.pause(at: time)
        } else {
            held.since = end(with: time)
        }
        turn = held
    }

    /// A drag across turns the 3D graph and a drag down tilts it; the turn under way stops where it is.
    mutating func drag(dx: Double, dy: Double, at time: TimeInterval) {
        guard target.three else { return }
        endTurn(at: time)
        fromCamera = fromCamera.dragged(dx: dx, dy: dy)
        target.camera = target.camera.dragged(dx: dx, dy: dy)
    }

    /// One more turn after a drag in 3D.
    mutating func dragEnded(at time: TimeInterval) {
        guard target.three, !reduceMotion else { return }
        turn = Turn(since: hovering ? nil : end(with: time))
    }

    /// Turned on, the turn stops where it is and later changes play at once; dragging still works.
    mutating func setReduceMotion(_ on: Bool, at time: TimeInterval) {
        reduceMotion = on
        guard on else { return }
        endTurn(at: time)
    }

    // MARK: Internals

    private struct Track: Sendable {
        let id: String
        let from: GraphPoint
        let to: GraphPoint
        let fromOpacity: Double
        let toOpacity: Double
        var delay: TimeInterval = 0
    }

    private struct LinkTrack: Sendable {
        let link: GraphLink
        let from: Double
        let to: Double
    }

    private struct Ring: Sendable {
        var radius: Double
        var opacity: Double
    }

    /// The one turn: the seconds turned before the last pause, and since when it has run again.
    private struct Turn: Sendable {
        var banked: TimeInterval = 0
        /// Nil while paused; may lie ahead, until a change has played.
        var since: TimeInterval?

        func elapsed(at time: TimeInterval) -> TimeInterval {
            min(GraphMotion.turn, banked + (since.map { max(0, time - $0) } ?? 0))
        }

        func angle(at time: TimeInterval) -> Double {
            2 * .pi * elapsed(at: time) / GraphMotion.turn
        }

        func runs(at time: TimeInterval) -> Bool {
            since != nil && elapsed(at: time) < GraphMotion.turn - GraphScene.epsilon
        }

        mutating func pause(at time: TimeInterval) {
            banked = elapsed(at: time)
            since = nil
        }
    }

    /// Where every drawn node, link, the origin and the orbit are at `time`, before projection.
    private struct State {
        var nodes: [String: (point: GraphPoint, opacity: Double)] = [:]
        var order: [String] = []
        var links: [String: (link: GraphLink, opacity: Double)] = [:]
        var linkOrder: [GraphLink] = []
        var origin: GraphPoint
        var orbit: Ring
    }

    /// Absorbs float error in times that land exactly on a boundary.
    private static let epsilon = 1e-9

    private static func key(_ link: GraphLink) -> String { "\(link.a)\u{1F}\(link.b)" }

    private func state(at time: TimeInterval) -> State {
        var result = State(origin: mix(fromOrigin, target.origin, progress(at: time)), orbit: orbitRing(at: time))
        for track in nodes {
            let (point, opacity) = state(of: track, at: time)
            guard opacity > 0 || track.toOpacity > 0, result.nodes[track.id] == nil else { continue }
            result.nodes[track.id] = (point, opacity)
            result.order.append(track.id)
        }
        let linkProgress = linkProgress(at: time)
        for track in links {
            let opacity = mix(track.from, track.to, linkProgress)
            let key = Self.key(track.link)
            guard opacity > 0 || track.to > 0, result.links[key] == nil else { continue }
            result.links[key] = (track.link, opacity)
            result.linkOrder.append(track.link)
        }
        return result
    }

    private func state(of track: Track, at time: TimeInterval) -> (GraphPoint, Double) {
        let p: Double
        if opening {
            p = GraphMotion.easeOutCubic(Self.unit((time - start - track.delay) / GraphMotion.openingFigure))
        } else {
            p = progress(at: time)
        }
        return (mix(track.from, track.to, p), mix(track.fromOpacity, track.toOpacity, p))
    }

    /// The camera, the origin, the orbit and every node outside the opening.
    private func progress(at time: TimeInterval) -> Double {
        duration > 0 ? GraphMotion.easeOutQuartic(Self.unit((time - start) / duration)) : 1
    }

    /// On opening the links fade in, linearly, over the last 55% of it.
    private func linkProgress(at time: TimeInterval) -> Double {
        guard opening else { return progress(at: time) }
        let share = GraphMotion.openingLinks
        return Self.unit(((time - start) / GraphMotion.openingLength - (1 - share)) / share)
    }

    private func baseCamera(at time: TimeInterval) -> GraphCamera {
        let p = progress(at: time)
        return GraphCamera(
            turn: mix(fromCamera.turn, target.camera.turn, p),
            tilt: mix(fromCamera.tilt, target.camera.tilt, p),
            distance: mix(fromCamera.distance, target.camera.distance, p),
            depth: mix(fromCamera.depth, target.camera.depth, p)
        )
    }

    private func orbitRing(at time: TimeInterval) -> Ring {
        let p = progress(at: time)
        return Ring(radius: mix(orbit.from.radius, orbit.to.radius, p), opacity: mix(orbit.from.opacity, orbit.to.opacity, p))
    }

    /// When a change shown at `time` has played: the turn waits for it.
    private func end(with time: TimeInterval) -> TimeInterval {
        max(time, start + length)
    }

    /// Stops the turn; what it has turned joins the cameras, so nothing jumps.
    private mutating func endTurn(at time: TimeInterval) {
        guard let turn else { return }
        let angle = turn.angle(at: time)
        fromCamera.turn += angle
        target.camera.turn += angle
        self.turn = nil
    }

    private static func unit(_ t: Double) -> Double {
        if t <= epsilon { return 0 }
        if t >= 1 - epsilon { return 1 }
        return t
    }

    private func mix(_ a: Double, _ b: Double, _ p: Double) -> Double {
        a == b ? a : a * (1 - p) + b * p
    }

    private func mix(_ a: GraphPoint, _ b: GraphPoint, _ p: Double) -> GraphPoint {
        GraphPoint(x: mix(a.x, b.x, p), y: mix(a.y, b.y, p), z: mix(a.z, b.z, p))
    }

    private func scaled(_ point: GraphPoint, _ factor: Double) -> GraphPoint {
        GraphPoint(x: point.x * factor, y: point.y * factor, z: point.z * factor)
    }
}
