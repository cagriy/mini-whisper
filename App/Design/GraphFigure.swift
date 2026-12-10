import MWGraph
import SwiftUI

/// The graph's marks (design §5 Graph page › Figures, Links, Meeting mark): bare filled SF Symbols
/// in `DS` colours. A figure is the node itself; nothing is drawn behind it.
enum GraphFigure {
    /// Marks meetings wherever they are counted or listed.
    static let meetingSymbol = "person.2.fill"

    static func symbol(_ kind: NodeKind) -> String {
        switch kind {
        case .person: "person.fill"
        case .project: "folder.fill"
        case .tag: "lightbulb.fill"
        }
    }

    /// A node's radius in points: clamp(5 + 2.1·√meetings, 7…14).
    static func radius(meetings: Int) -> CGFloat {
        min(14, max(7, 5 + 2.1 * CGFloat(Double(max(meetings, 0)).squareRoot())))
    }

    /// A link's width in points: 0.6 + 0.34·weight, at most 2.6.
    static func linkWidth(weight: Int) -> CGFloat {
        min(2.6, 0.6 + 0.34 * CGFloat(max(weight, 0)))
    }

    /// The figure's drawn size, the longer side of its symbol.
    static func size(radius: CGFloat) -> CGFloat {
        2.15 * radius
    }

    /// Draws a node's figure centred on `point`. `depth` runs from 0, flat, to 1, full 3D: the soft
    /// tone is set back 2.2 pt right and 1.6 pt down by it, and as opaque as it is.
    static func draw(
        _ kind: NodeKind, radius: CGFloat, at point: CGPoint, depth: CGFloat = 0, in context: inout GraphicsContext
    ) {
        let size = size(radius: radius)
        if depth > 0 {
            var soft = context
            soft.opacity *= depth
            let back = CGPoint(x: point.x + 2.2 * depth, y: point.y + 1.6 * depth)
            draw(symbol(kind), size: size, at: back, in: DS.Colors.graphSoft(kind), on: &soft)
        }
        draw(symbol(kind), size: size, at: point, in: DS.Colors.graph(kind), on: &context)
    }

    /// Draws the meeting mark, `size` on its longer side, centred on `point`.
    static func drawMeetingMark(size: CGFloat, at point: CGPoint, in context: inout GraphicsContext) {
        draw(meetingSymbol, size: size, at: point, in: DS.Colors.textTertiary, on: &context)
    }

    /// The symbol fitted into a `size` square, its aspect kept.
    private static func draw(
        _ name: String, size: CGFloat, at point: CGPoint, in colour: Color, on context: inout GraphicsContext
    ) {
        var image = context.resolve(Image(systemName: name).resizable())
        image.shading = .color(colour)
        let natural = image.size
        let scale = size / max(natural.width, natural.height, 1)
        let drawn = CGSize(width: natural.width * scale, height: natural.height * scale)
        context.draw(image, in: CGRect(
            x: point.x - drawn.width / 2, y: point.y - drawn.height / 2, width: drawn.width, height: drawn.height
        ))
    }
}

/// A node's figure at a fixed size, for the legend and the mover rows.
struct GraphFigureView: View {
    let kind: NodeKind
    var size: CGFloat

    var body: some View {
        Image(systemName: GraphFigure.symbol(kind))
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(DS.Colors.graph(kind))
            .accessibilityHidden(true)
    }
}

/// The meeting mark, `person.2.fill` in `color.text.tertiary`.
struct MeetingMark: View {
    var size: CGFloat

    var body: some View {
        Image(systemName: GraphFigure.meetingSymbol)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(DS.Colors.textTertiary)
            .accessibilityHidden(true)
    }
}
