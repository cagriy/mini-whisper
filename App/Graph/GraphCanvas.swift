import AppKit
import MWGraph
import SwiftUI

/// Where a tap lands on the graph and where a link ends (design §5 Control flow › Clicks; Interfaces ›
/// Graph page › Links).
enum GraphGeometry {
    /// A figure at its drawn place, its radius scaled as drawn.
    struct Figure: Equatable {
        let id: String
        let centre: CGPoint
        let radius: CGFloat
    }

    /// A movement this long or longer is a drag, not a tap.
    static let dragThreshold: CGFloat = 4
    /// Links stop this far short of each figure, which a `Canvas` cannot outline cheaply as the mockup does.
    static let linkGap: CGFloat = 3

    /// How far from its centre a figure still takes a tap.
    static func reach(radius: CGFloat) -> CGFloat {
        max(20, 1.15 * radius + 6)
    }

    /// The nearest figure whose reach holds `point`.
    static func hit(_ point: CGPoint, among figures: [Figure]) -> String? {
        figures
            .map { (id: $0.id, distance: hypot(point.x - $0.centre.x, point.y - $0.centre.y), reach: reach(radius: $0.radius)) }
            .filter { $0.distance <= $0.reach }
            .min { $0.distance < $1.distance }?
            .id
    }

    /// The 3D focus view's neighbours: the sphere stretched across and flattened, as in the mockup.
    static func focusSphere(count: Int, radius: Double) -> [GraphPoint] {
        GraphLayout.sphere(count: count, radius: radius).map { GraphPoint(x: $0.x * 1.2, y: $0.y * 0.92, z: $0.z) }
    }

    /// `GraphLayout.settle3D`'s points, laid out for a 672-pt canvas, on one `width` wide.
    static func scaled(_ points: [String: GraphPoint], width: Double) -> [String: GraphPoint] {
        let factor = width / GraphCamera.referenceWidth
        return points.mapValues { GraphPoint(x: $0.x * factor, y: $0.y * factor, z: $0.z * factor) }
    }

    /// The top-leading corner of a neighbour's label, `width` by `lineHeight`. In 2D it sits beside the
    /// figure on the orbit's flanks, away from the centre, and over or under it at the top and the
    /// bottom; in 3D, as the sphere turns, always under it.
    static func neighbourLabel(
        at point: CGPoint, radius: CGFloat, centre: CGPoint?, width: CGFloat, lineHeight: CGFloat, three: Bool
    ) -> CGPoint {
        let under = CGPoint(x: point.x - width / 2, y: point.y + radius + 6)
        guard !three else { return under }
        let dx = point.x - (centre?.x ?? point.x), dy = point.y - (centre?.y ?? point.y)
        let across = dx / max(hypot(dx, dy), 1)
        if across > 0.15 { return CGPoint(x: point.x + radius + 9, y: point.y - lineHeight / 2) }
        if across < -0.15 { return CGPoint(x: point.x - radius - 9 - width, y: point.y - lineHeight / 2) }
        return dy > 0 ? under : CGPoint(x: under.x, y: point.y - radius - 6 - lineHeight)
    }

    static func isDrag(_ translation: CGSize) -> Bool {
        hypot(translation.width, translation.height) >= dragThreshold
    }

    /// A link's ends, each `linkGap` beyond its figure's half size; nil when the figures leave no room
    /// for a line.
    static func linkEnds(
        from a: CGPoint, radius ra: CGFloat, to b: CGPoint, radius rb: CGFloat
    ) -> (start: CGPoint, end: CGPoint)? {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = hypot(dx, dy)
        let startGap = GraphFigure.size(radius: ra) / 2 + linkGap
        let endGap = GraphFigure.size(radius: rb) / 2 + linkGap
        guard length > startGap + endGap else { return nil }
        let ux = dx / length, uy = dy / length
        return (CGPoint(x: a.x + ux * startGap, y: a.y + uy * startGap), CGPoint(x: b.x - ux * endGap, y: b.y - uy * endGap))
    }
}

/// What the canvas draws: where the graph rests, and how each node looks there.
struct GraphPicture: Equatable {
    /// One node beside the point the scene gives it.
    struct Look: Equatable {
        enum Role: Equatable {
            /// The whole view; a strong name is one of the six leading.
            case whole(strong: Bool)
            case centre
            case neighbour(shared: Int)
        }

        let node: GraphNode
        let radius: CGFloat
        let role: Role
    }

    var target: GraphScene.Target
    var looks: [String: Look]

    /// The focus centre's radius.
    static let centreRadius: CGFloat = 16
    /// The whole view's middle stands this far above the canvas's.
    static let wholeLift = 6.0
    /// The focus orbit's radius beside the list, and with the list stacked under the graph; in 3D the
    /// radius of the sphere.
    static let orbit = 104.0
    static let stackedOrbit = 132.0
    /// Beside the list the centre stands at this share of the width, as in the mockup (200 of 672 pt).
    static let focusCentre = 200.0 / 672
    /// The focus centre stands this far above the canvas's middle, leaving room for its name.
    static let focusLift = 8.0
    /// The whole view's leading names drawn in `color.text`.
    static let strongNames = 6
    /// A neighbour's name longer than this is cut, so the orbit's labels keep clear of the list.
    static let neighbourName = 13

    /// How the canvas moves from `old` to `new` once any opening has played: the same nodes on a new
    /// size move at once, and so does the first picture of a return, which finds the scene showing it
    /// already, turned as it was left in 3D (R3); anything else, the switch between 2D and 3D included,
    /// glides.
    static func motion(from old: GraphPicture?, to new: GraphPicture, showing: GraphScene.Target) -> GraphScene.Motion {
        if let old {
            let same = old.looks == new.looks && old.target.links == new.target.links
                && old.target.three == new.target.three
            return same ? .none : .change
        }
        var shown = showing
        if shown.three, new.target.three {
            shown.camera.turn = new.target.camera.turn
            shown.camera.tilt = new.target.camera.tilt
        }
        return shown == new.target ? .none : .change
    }

    /// The whole view: in 2D its labels measured to keep clear of each other, in 3D in the ball
    /// `settle3D` fills.
    @MainActor
    static func whole(_ nodes: [GraphNode], links: [GraphLink], size: CGSize, three: Bool) -> GraphPicture {
        let label = DS.TextStyle.meta
        let layout = nodes.map { node in
            let measured = (node.name as NSString).size(withAttributes: [.font: label.nsFont])
            return LayoutNode(
                id: node.id, label: GraphSize(width: measured.width.rounded(.up), height: label.lineHeight),
                radius: GraphFigure.radius(meetings: node.meetings)
            )
        }
        let origin = GraphPoint(x: size.width / 2, y: size.height / 2 - wholeLift)
        // Relative to the origin.
        let points = three
            ? GraphGeometry.scaled(GraphLayout.settle3D(layout, links: links), width: size.width)
            : GraphLayout.settle2D(layout, links: links, size: GraphSize(width: size.width, height: size.height))
                .mapValues { GraphPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
        var looks: [String: Look] = [:]
        let placements = nodes.enumerated().compactMap { rank, node -> GraphScene.Placement? in
            guard let point = points[node.id] else { return nil }
            looks[node.id] = Look(
                node: node, radius: GraphFigure.radius(meetings: node.meetings),
                role: .whole(strong: rank < strongNames)
            )
            return GraphScene.Placement(id: node.id, point: point)
        }
        return GraphPicture(
            target: GraphScene.Target(
                nodes: placements, links: links, origin: origin, orbit: 0,
                camera: GraphScene.camera(three: three, width: size.width), focus: false
            ),
            looks: looks
        )
    }

    /// The focus view: the centre on its orbit with the neighbours round it, or in 3D on a sphere round
    /// it with no orbit drawn.
    static func focus(_ focus: GraphFocus, size: CGSize, stacked: Bool, three: Bool) -> GraphPicture {
        let radius = stacked ? stackedOrbit : orbit
        let origin = GraphPoint(
            x: stacked ? size.width / 2 : size.width * focusCentre, y: size.height / 2 - focusLift
        )
        let points = three
            ? GraphGeometry.focusSphere(count: focus.neighbours.count, radius: radius)
            : GraphLayout.orbit(count: focus.neighbours.count, radius: radius)
        var looks = [focus.centre.id: Look(node: focus.centre, radius: centreRadius, role: .centre)]
        var placements = [GraphScene.Placement(id: focus.centre.id, point: GraphPoint(x: 0, y: 0))]
        for (neighbour, point) in zip(focus.neighbours, points) {
            looks[neighbour.node.id] = Look(
                node: neighbour.node, radius: GraphFigure.radius(meetings: neighbour.shared),
                role: .neighbour(shared: neighbour.shared)
            )
            placements.append(GraphScene.Placement(id: neighbour.node.id, point: point))
        }
        return GraphPicture(
            target: GraphScene.Target(
                nodes: placements, links: focus.neighbours.map(\.link), origin: origin, orbit: three ? 0 : radius,
                camera: GraphScene.camera(three: three, width: size.width), focus: true
            ),
            looks: looks
        )
    }
}

/// Draws the model's scene in a `Canvas` that redraws only while it moves (R36): nearer figures over
/// farther ones, each in 3D over its soft tone and fading with depth. Hover, taps, a drag that turns the
/// 3D graph, and one accessibility button a drawn node (R37).
struct GraphCanvas: View {
    @Bindable var model: GraphModel
    let picture: GraphPicture
    let size: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Changed when a motion ends, so the timeline's pause is read again.
    @State private var rested = 0
    /// Every look shown since the canvas appeared, so leaving nodes keep theirs while they fade.
    @State private var looks: [String: GraphPicture.Look] = [:]
    /// The drag's movement handed to the scene so far; nil until the movement is a drag.
    @State private var dragged: CGSize?

    private struct Showing: Equatable {
        let picture: GraphPicture
        let playID: Int
    }

    private static var now: TimeInterval { Date().timeIntervalSinceReferenceDate }

    var body: some View {
        let _ = rested
        let running = model.scene.isAnimating(at: Self.now)
        let dimming = dimming
        TimelineView(.animation(paused: !running)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let frame = model.scene.frame(at: time)
            Canvas { canvas, _ in draw(frame, dimming: dimming, in: &canvas) }
                .onChange(of: model.scene.isAnimating(at: time)) { _, moving in
                    if !moving { rested += 1 }
                }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): hover(hit(point))
            case .ended: hover(nil)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    guard dragged != nil || GraphGeometry.isDrag(drag.translation) else { return }
                    let done = dragged ?? .zero
                    let dx = drag.translation.width - done.width, dy = drag.translation.height - done.height
                    model.scene.drag(dx: dx, dy: dy, at: Self.now)
                    dragged = drag.translation
                }
                .onEnded { drag in
                    defer { dragged = nil }
                    if dragged != nil || GraphGeometry.isDrag(drag.translation) {
                        model.scene.dragEnded(at: Self.now)
                    } else if let id = hit(drag.location) {
                        activate(id)
                    }
                }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(summary)
        .accessibilityChildren { buttons }
        .onChange(of: reduceMotion, initial: true) { model.scene.setReduceMotion(reduceMotion, at: Self.now) }
        .onChange(of: Showing(picture: picture, playID: model.playID), initial: true) { old, new in
            show(new.picture, replacing: old == new ? nil : old.picture)
        }
    }

    // MARK: Showing

    /// A new opening plays; otherwise `GraphPicture.motion` decides.
    private func show(_ picture: GraphPicture, replacing old: GraphPicture?) {
        let motion: GraphScene.Motion
        if model.played != model.playID {
            model.played = model.playID
            motion = .opening
            looks = picture.looks
        } else {
            motion = GraphPicture.motion(from: old, to: picture, showing: model.scene.target)
        }
        looks.merge(picture.looks) { $1 }
        hover(nil)
        model.scene.show(picture.target, at: Self.now, motion: motion)
    }

    // MARK: Pointer

    private func hit(_ point: CGPoint) -> String? {
        let figures = model.scene.frame(at: Self.now).nodes.compactMap { node -> GraphGeometry.Figure? in
            guard node.opacity > 0.05, let look = picture.looks[node.id] else { return nil }
            return GraphGeometry.Figure(id: node.id, centre: CGPoint(x: node.x, y: node.y), radius: look.radius * node.scale)
        }
        return GraphGeometry.hit(point, among: figures)
    }

    private func hover(_ id: String?) {
        guard id != model.hovered else { return }
        model.hovered = id
        model.scene.hover(id != nil, at: Self.now)
    }

    /// A click on a node, or its accessibility button: any node but the centre becomes the centre.
    private func activate(_ id: String) {
        guard id != model.focus?.centre.id else { return }
        model.push(id)
    }

    // MARK: Drawing

    /// The whole view's hover: the hovered node, the nodes linked to it and its links stay; the rest fade.
    private struct Dimming {
        let hovered: String
        let linked: Set<String>

        func hot(_ link: GraphLink) -> Bool { link.a == hovered || link.b == hovered }
    }

    private static let fadedNode = 0.28
    private static let fadedLink = 0.18

    private var dimming: Dimming? {
        guard model.focus == nil, let hovered = model.hovered, let graph = model.content?.graph else { return nil }
        var linked: Set<String> = [hovered]
        for link in graph.links where link.a == hovered || link.b == hovered {
            linked.insert(link.a == hovered ? link.b : link.a)
        }
        return Dimming(hovered: hovered, linked: linked)
    }

    /// The picture's own, before the first show has merged it in.
    private func look(_ id: String) -> GraphPicture.Look? {
        looks[id] ?? picture.looks[id]
    }

    private func draw(_ frame: GraphScene.Frame, dimming: Dimming?, in canvas: inout GraphicsContext) {
        if frame.orbit.opacity > 0, frame.orbit.radius > 0 {
            var ring = canvas
            ring.opacity = frame.orbit.opacity
            let r = frame.orbit.radius
            ring.stroke(
                Path(ellipseIn: CGRect(x: frame.orbit.x - r, y: frame.orbit.y - r, width: 2 * r, height: 2 * r)),
                with: .color(DS.Colors.line), lineWidth: DS.Size.hairline
            )
        }

        let placed = Dictionary(frame.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for drawn in frame.links {
            let link = drawn.link
            guard let a = placed[link.a], let b = placed[link.b], let lookA = look(link.a), let lookB = look(link.b),
                  let ends = GraphGeometry.linkEnds(
                      from: CGPoint(x: a.x, y: a.y), radius: lookA.radius * a.scale,
                      to: CGPoint(x: b.x, y: b.y), radius: lookB.radius * b.scale
                  )
            else { continue }
            let hot = dimming?.hot(link) ?? false
            var line = canvas
            line.opacity = drawn.opacity * (dimming == nil || hot ? 1 : Self.fadedLink)
            var path = Path()
            path.move(to: ends.start)
            path.addLine(to: ends.end)
            line.stroke(
                path, with: .color(hot ? DS.Colors.accent : DS.Colors.link(weight: link.meetings)),
                style: StrokeStyle(lineWidth: GraphFigure.linkWidth(weight: link.meetings), lineCap: .round)
            )
        }

        let centre = frame.nodes.first { look($0.id)?.role == .centre }
        for node in frame.nodes {
            guard let look = look(node.id) else { continue }
            var figure = canvas
            figure.opacity = node.opacity * (dimming.map { $0.linked.contains(node.id) ? 1 : Self.fadedNode } ?? 1)
            let point = CGPoint(x: node.x, y: node.y)
            let radius = look.radius * node.scale
            GraphFigure.draw(look.node.kind, radius: radius, at: point, depth: frame.depth, in: &figure)
            label(
                look, at: point, radius: radius, centre: centre.map { CGPoint(x: $0.x, y: $0.y) },
                three: picture.target.three, in: &figure
            )
        }
    }

    /// A name's top sits `radius + 6` under its figure, as `LayoutNode.box` keeps clear; a neighbour's
    /// carries the meetings it shares, where `GraphGeometry.neighbourLabel` puts it.
    private func label(
        _ look: GraphPicture.Look, at point: CGPoint, radius: CGFloat, centre: CGPoint?, three: Bool,
        in context: inout GraphicsContext
    ) {
        let meta = DS.TextStyle.meta
        let top = point.y + radius + 6
        switch look.role {
        case .whole(let strong):
            write(
                Text(look.node.name).font(meta.font), strong ? DS.Colors.text : DS.Colors.textSecondary,
                at: CGPoint(x: point.x, y: top), anchor: .top, in: &context
            )
        case .centre:
            let title = DS.TextStyle.titleDialog
            write(
                Text(look.node.name).font(title.font), DS.Colors.text,
                at: CGPoint(x: point.x, y: top), anchor: .top, in: &context
            )
            let count = Text(Self.meetings(look.node.meetings)).font(meta.font)
            let mark: CGFloat = 12
            let width = mark + 4 + context.resolve(count).measure(in: Self.unbounded).width
            let x0 = point.x - width / 2, line = top + title.lineHeight
            GraphFigure.drawMeetingMark(size: mark, at: CGPoint(x: x0 + mark / 2, y: line + meta.lineHeight / 2), in: &context)
            write(count, DS.Colors.textSecondary, at: CGPoint(x: x0 + mark + 4, y: line), anchor: .topLeading, in: &context)
        case .neighbour(let shared):
            let name = look.node.name.count > GraphPicture.neighbourName
                ? look.node.name.prefix(GraphPicture.neighbourName - 1) + "…"
                : look.node.name
            let nameText = Text(name).font(meta.font), countText = Text("\(shared)").font(meta.font)
            let mark: CGFloat = 11
            let nameWidth = context.resolve(nameText).measure(in: Self.unbounded).width
            let total = nameWidth + 6 + mark + 3 + context.resolve(countText).measure(in: Self.unbounded).width
            let corner = GraphGeometry.neighbourLabel(
                at: point, radius: radius, centre: centre, width: total, lineHeight: meta.lineHeight, three: three
            )
            let x0 = corner.x, line = corner.y
            write(nameText, DS.Colors.textSecondary, at: CGPoint(x: x0, y: line), anchor: .topLeading, in: &context)
            GraphFigure.drawMeetingMark(
                size: mark, at: CGPoint(x: x0 + nameWidth + 6 + mark / 2, y: line + meta.lineHeight / 2), in: &context
            )
            write(
                countText, DS.Colors.textTertiary, at: CGPoint(x: x0 + nameWidth + 6 + mark + 3, y: line),
                anchor: .topLeading, in: &context
            )
        }
    }

    private static let unbounded = CGSize(width: 1_000, height: 100)

    /// Text over a canvas-coloured edge, so a link passing under a label does not run through its letters.
    private func write(
        _ text: Text, _ colour: Color, at point: CGPoint, anchor: UnitPoint, in context: inout GraphicsContext
    ) {
        let edge = context.resolve(text.foregroundStyle(DS.Colors.canvas))
        for (dx, dy) in Self.edge {
            context.draw(edge, at: CGPoint(x: point.x + dx, y: point.y + dy), anchor: anchor)
        }
        context.draw(context.resolve(text.foregroundStyle(colour)), at: point, anchor: anchor)
    }

    private static let edge: [(CGFloat, CGFloat)] = [
        (-1.5, 0), (1.5, 0), (0, -1.5), (0, 1.5), (-1, -1), (1, -1), (-1, 1), (1, 1),
    ]

    // MARK: Accessibility

    private var summary: String {
        if let focus = model.focus {
            let links = focus.neighbours.count
            return "\(focus.centre.name): \(Self.meetings(focus.centre.meetings)), \(links) \(links == 1 ? "link" : "links")"
        }
        return "People and topics: \(picture.target.nodes.count) shown"
    }

    /// One button a drawn node, in rank order, where the node rests.
    private var buttons: some View {
        let frame = model.scene.frame(at: Self.now)
        let placed = Dictionary(frame.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ZStack(alignment: .topLeading) {
            ForEach(picture.target.nodes, id: \.id) { placement in
                if let node = placed[placement.id], let look = picture.looks[placement.id] {
                    let side = GraphFigure.size(radius: look.radius * node.scale)
                    Color.clear
                        .frame(width: side, height: side)
                        .position(x: node.x, y: node.y)
                        .accessibilityElement()
                        .accessibilityLabel(Self.spoken(look))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { activate(placement.id) }
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private static func spoken(_ look: GraphPicture.Look) -> String {
        if case .neighbour(let shared) = look.role {
            return "\(look.node.name), \(shared) \(shared == 1 ? "meeting" : "meetings") shared"
        }
        return "\(look.node.name), \(look.node.kind.rawValue), \(meetings(look.node.meetings))"
    }

    static func meetings(_ count: Int) -> String {
        count == 1 ? "1 meeting" : "\(count) meetings"
    }
}
