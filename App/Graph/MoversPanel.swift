import MWGraph
import SwiftUI

/// Rising and fading (design §5 Interfaces › Graph page › Rising and fading; R15–R17): two columns of
/// up to three rows, each opening its node's focus. Not drawn when the list is empty.
struct MoversPanel: View {
    let model: GraphModel
    let movers: MoverList

    var body: some View {
        TimelinePanel("Rising and fading") {
            HStack(alignment: .top, spacing: DS.Space.s10) {
                column("Rising", movers.rising, arrow: "arrow.up.right")
                column("Fading", movers.fading, arrow: "arrow.down.right")
            }
            Text(
                "Share of your meetings in the last 30 days, against the 30 days before. The range above does not"
                    + " change this list."
            )
            .textStyle(.meta)
            .foregroundStyle(DS.Colors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func column(_ title: String, _ movers: [Mover], arrow: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s1) {
            Text(title)
                .textStyle(DS.TextStyle.meta.weight(.medium))
                .foregroundStyle(DS.Colors.textTertiary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: DS.Size.hairline) {
                ForEach(movers, id: \.id) { mover in
                    MoverRow(mover: mover, arrow: arrow) { Task { await model.open(mover) } }
                }
            }
            // The rows' hover fill reaches past the column's edges, as the focus list's does.
            .padding(.horizontal, -DS.Space.s4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "31%" and "was 12%", in whole percents.
    static func figures(_ mover: Mover) -> (share: String, before: String) {
        ("\(percent(mover.share))%", "was \(percent(mover.shareBefore))%")
    }

    /// "Field study, project, 31% was 12%".
    static func spoken(_ mover: Mover) -> String {
        let figures = figures(mover)
        return "\(mover.name), \(mover.kind.rawValue), \(figures.share) \(figures.before)"
    }

    private static func percent(_ share: Double) -> Int {
        Int((share * 100).rounded())
    }
}

/// The arrow, the node's figure, its name and its two shares.
private struct MoverRow: View {
    let mover: Mover
    let arrow: String
    let open: () -> Void

    @State private var hovered = false

    var body: some View {
        let figures = MoversPanel.figures(mover)
        Button(action: open) {
            HStack(spacing: DS.Space.s4) {
                Image(systemName: arrow)
                    .font(DS.TextStyle.meta.font)
                    .foregroundStyle(DS.Colors.textTertiary)
                    .frame(width: 14, height: 14)
                GraphFigureView(kind: mover.kind, size: 15)
                Text(mover.name)
                    .textStyle(DS.TextStyle.body.weight(.medium))
                    .foregroundStyle(DS.Colors.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                (Text(figures.share + " ").foregroundStyle(DS.Colors.textSecondary)
                    + Text(figures.before).foregroundStyle(DS.Colors.textTertiary))
                    .textStyle(.meta)
                    .monospacedDigit()
                    .fixedSize()
            }
            .padding(.vertical, DS.Space.s3)
            .padding(.horizontal, DS.Space.s4)
            .background(RoundedRectangle(cornerRadius: DS.Radius.row).fill(hovered ? DS.Colors.hover : Color.clear))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.row))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(MoversPanel.spoken(mover))
    }
}
