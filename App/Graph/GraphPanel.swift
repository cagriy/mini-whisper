import MWGraph
import SwiftUI

/// The People and topics panel (design §5 Interfaces › Graph page; R8, R10–R12, R14, R37): the Back
/// pill, the 2D / 3D and kinds switches, the graph with its focus list, the hover line and legend, the
/// caption, and the pointer to Tag older meetings.
struct GraphPanel: View {
    @Bindable var model: GraphModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    /// Laid out again for a new cut, focus or size only, never a frame.
    @State private var picture: GraphPicture?

    /// A column narrower than this puts the focus list under the graph.
    private static let stackedBelow: CGFloat = 620
    private static let listWidth: CGFloat = 236
    private static let stackedListHeight: CGFloat = 250
    /// The canvas is the column's width by 430/672 of it.
    private static let aspect: CGFloat = 430 / 672

    private var stacked: Bool { width < Self.stackedBelow }
    private var canvasSize: CGSize { CGSize(width: width, height: (width * Self.aspect).rounded()) }

    private struct Layout: Equatable {
        let nodes: [GraphNode]
        let links: [GraphLink]
        let focus: GraphFocus?
        let size: CGSize
        let stacked: Bool
        let three: Bool
    }

    var body: some View {
        TimelinePanel("People and topics", showsHeading: false) {
            heading
            if let hint = model.graphHint {
                Text(hint)
                    .textStyle(.body)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .padding(.vertical, DS.Space.s8)
            } else {
                graph
                foot
                Text(caption)
                    .textStyle(.meta)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let pointer = model.pointer {
                StatusLine(pointer, .info) {
                    Button("Open Settings › Meetings", action: model.openMeetingsSettings)
                        .buttonStyle(.pill(size: .small))
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(
            of: Layout(
                nodes: model.whole.nodes, links: model.whole.links, focus: model.focus, size: canvasSize,
                stacked: stacked, three: model.dimensions == .three
            ),
            initial: true
        ) { _, layout in
            picture = Self.picture(for: layout)
        }
    }

    private var heading: some View {
        HStack(spacing: DS.Space.s5) {
            if let back = model.backLabel {
                Button { model.back() } label: { Label(back, systemImage: "chevron.left") }
                    .buttonStyle(.pill(size: .small))
            }
            Text("People and topics")
                .textStyle(.heading)
                .foregroundStyle(DS.Colors.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            SegmentedPill(
                selection: Binding(get: { model.dimensions }, set: { model.setDimensions($0) }),
                options: [(.two, "2D"), (.three, "3D")]
            )
            .accessibilityLabel("View")
            SegmentedPill(
                selection: Binding(get: { model.kinds }, set: { kinds in Task { await model.setKinds(kinds) } }),
                options: [(.people, "People"), (.topics, "Topics"), (.both, "Both")]
            )
            .accessibilityLabel("Show")
        }
        .frame(minHeight: DS.Size.controlSmall)
    }

    @ViewBuilder private var graph: some View {
        if let picture, width > 0 {
            let canvas = GraphCanvas(model: model, picture: picture, size: canvasSize)
            Group {
                if stacked {
                    VStack(alignment: .leading, spacing: DS.Space.s6) {
                        canvas
                        if let focus = model.focus {
                            FocusList(model: model, focus: focus)
                                .frame(maxHeight: Self.stackedListHeight)
                                .padding(.top, DS.Space.s6)
                                .hairline(.top)
                                .transition(.opacity)
                        }
                    }
                } else {
                    canvas.overlay(alignment: .trailing) {
                        if let focus = model.focus {
                            FocusList(model: model, focus: focus)
                                .padding(.leading, DS.Space.s8)
                                .frame(width: Self.listWidth, height: canvasSize.height)
                                .background(DS.Colors.canvas)
                                .hairline(.leading)
                                .transition(.opacity)
                        }
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: GraphMotion.focusList), value: model.focus?.centre.id)
        }
    }

    /// The hover line, then the legend, side by side while they fit.
    private var foot: some View {
        let line = Text(hoverLine).textStyle(.meta).foregroundStyle(DS.Colors.textSecondary)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.Space.s8) {
                line
                Spacer(minLength: 0)
                legend
            }
            VStack(alignment: .leading, spacing: DS.Space.s3) {
                line
                legend
            }
        }
    }

    private var legend: some View {
        HStack(spacing: DS.Space.s8) {
            key(GraphFigureView(kind: .person, size: 15), "Person")
            key(GraphFigureView(kind: .project, size: 15), "Project")
            key(GraphFigureView(kind: .tag, size: 15), "Tag")
            key(MeetingMark(size: 14), "Meetings")
        }
    }

    private func key(_ figure: some View, _ title: String) -> some View {
        HStack(spacing: DS.Space.s3) {
            figure
            Text(title).textStyle(.meta).foregroundStyle(DS.Colors.textSecondary)
        }
    }

    private var hoverLine: String {
        let graph = model.content?.graph
        let node = model.hovered.flatMap { id in graph?.nodes.first { $0.id == id } }
        let linked = node.map { node in graph?.links.count { $0.a == node.id || $0.b == node.id } ?? 0 } ?? 0
        return Self.hoverLine(node, linked: linked, three: model.dimensions == .three)
    }

    /// The line under the graph: the hovered node, or at rest what a click does, and in 3D a drag.
    static func hoverLine(_ node: GraphNode?, linked: Int, three: Bool) -> String {
        guard let node else {
            return (three ? "Drag to turn the graph. " : "") + "Click a person or topic to see its meetings."
        }
        return "\(node.name) · \(node.kind.rawValue) · \(GraphCanvas.meetings(node.meetings)) · linked to \(linked)"
            + (linked == 1 ? " other" : " others")
    }

    private var caption: String {
        model.focus == nil
            ? "From the meetings you keep: the \(model.whole.nodes.count) people and topics you meet most. A thicker"
                + " line means more meetings shared."
            : "Its strongest links, with the meetings each shares. Click a neighbour to walk on; Esc steps back."
    }

    private static func picture(for layout: Layout) -> GraphPicture? {
        guard layout.size.width > 0 else { return nil }
        if let focus = layout.focus {
            return .focus(focus, size: layout.size, stacked: layout.stacked, three: layout.three)
        }
        return .whole(layout.nodes, links: layout.links, size: layout.size, three: layout.three)
    }
}

/// The centre's meetings, newest first (R11). Hovering a neighbour marks the meetings it shares.
private struct FocusList: View {
    let model: GraphModel
    let focus: GraphFocus

    /// Rows a hovered neighbour does not share fade to this.
    private static let unshared = 0.3

    var body: some View {
        let marked = model.hovered.flatMap { id in focus.neighbours.first { $0.node.id == id } }
        let shared = marked.map { Set($0.meetings) }
        VStack(alignment: .leading, spacing: DS.Space.s3) {
            header(marked)
            ScrollView {
                VStack(spacing: DS.Size.hairline) {
                    ForEach(focus.meetings, id: \.self) { id in
                        if let facet = model.content?.meetings[id] {
                            FocusRow(facet: facet) { Task { await model.open(meeting: id) } }
                                .opacity(shared.map { $0.contains(id) ? 1 : Self.unshared } ?? 1)
                        }
                    }
                }
            }
        }
    }

    private func header(_ marked: GraphFocus.Neighbour?) -> some View {
        let count = marked?.shared ?? focus.centre.meetings
        let with = marked.map { "with \(focus.centre.name) and \($0.node.name)" } ?? "with \(focus.centre.name)"
        return HStack(spacing: DS.Space.s3) {
            MeetingMark(size: 15)
            (Text(GraphCanvas.meetings(count)).fontWeight(.medium).foregroundStyle(DS.Colors.text)
                + Text(" " + with).foregroundStyle(DS.Colors.textSecondary))
                .textStyle(.body)
        }
        // In line with the rows' own padding.
        .padding(.horizontal, DS.Space.s4)
    }
}

/// A meeting: the mark, its title, and under it the project, the day and the length.
private struct FocusRow: View {
    let facet: MeetingFacet
    let open: () -> Void

    @State private var hovered = false

    private static let day = MeetingsListModel.formatter("d MMM", .current)

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: DS.Space.s4) {
                MeetingMark(size: 15).padding(.top, DS.Space.s1)
                VStack(alignment: .leading, spacing: 0) {
                    Text(facet.title)
                        .textStyle(DS.TextStyle.body.weight(.medium))
                        .foregroundStyle(DS.Colors.text)
                        .lineLimit(1)
                    meta.textStyle(.meta).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, DS.Space.s3)
            .padding(.horizontal, DS.Space.s4)
            .background(RoundedRectangle(cornerRadius: DS.Radius.row).fill(hovered ? DS.Colors.hover : Color.clear))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.row))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }

    private var meta: Text {
        let when = Text("\(Self.day.string(from: facet.start)) · \(MeetingsListModel.duration(facet.duration))")
            .foregroundStyle(DS.Colors.textTertiary)
        guard let project = facet.project else { return when }
        return Text(project).fontWeight(.medium).foregroundStyle(DS.Colors.accent)
            + Text(" · ").foregroundStyle(DS.Colors.textTertiary) + when
    }
}
