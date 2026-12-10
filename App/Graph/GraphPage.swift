import MWGraph
import SwiftUI

/// The Graph page (design §5 Interfaces › Graph page; R1, R13, R14): the sub line with the range
/// switch, the empty state, and the three panels in page order. A return keeps the focus and the place
/// it was left at.
struct GraphPage: View {
    @Bindable var model: GraphModel

    private typealias Panel = GraphModel.Panel

    private static let space = "graph"

    var body: some View {
        PageColumn("Graph", scrollPosition: $model.anchor, coordinateSpace: Self.space) {
            if let state = model.state {
                // An empty range other than All time keeps its switch, to step back out of it.
                subLine(showsRange: state != .empty || model.range != .all)
                if state == .empty {
                    EmptyState(
                        "Nothing to show yet",
                        message: "Record a few meetings. The people you meet and the topics you cover appear here,"
                            + " and stay on this Mac."
                    )
                } else {
                    VStack(alignment: .leading, spacing: DS.Space.s10) {
                        ForEach(Panel.allCases, id: \.self) { panel($0).id($0) }
                    }
                    .scrollTargetLayout()
                }
            }
        }
    }

    /// The range switch at the trailing edge, under the text when the column is too narrow for both.
    private func subLine(showsRange: Bool) -> some View {
        let text = Text("From the meetings you keep · Built on this Mac")
            .textStyle(.body)
            .foregroundStyle(DS.Colors.textSecondary)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.Space.s6) {
                text
                Spacer(minLength: 0)
                if showsRange { rangeSwitch }
            }
            VStack(alignment: .leading, spacing: DS.Space.s4) {
                text
                if showsRange { rangeSwitch }
            }
        }
        .padding(.top, -DS.Space.s5)
    }

    private var rangeSwitch: some View {
        SegmentedPill(
            selection: Binding(get: { model.range }, set: { range in Task { await model.setRange(range) } }),
            options: [(.all, "All time"), (.last12Months, "Last 12 months"), (.last90Days, "Last 90 days")]
        )
        .accessibilityLabel("Range")
    }

    @ViewBuilder
    private func panel(_ panel: Panel) -> some View {
        switch panel {
        case .graph: GraphPanel(model: model)
        case .movers: if let movers = model.movers { MoversPanel(model: model, movers: movers) }
        case .words: WordsPanel(model: model)
        }
    }
}
