import SwiftUI

/// Lays chips out left to right, starting a new line where the next would not fit. The word cloud
/// centres its lines and sets each line's words on one baseline.
struct FlowLayout: Layout {
    var spacing = DS.Space.s3
    /// Between lines; `spacing` when nil.
    var lineSpacing: CGFloat?
    /// Each line centred in the width, not from the leading edge.
    var centred = false
    /// Items on a line share their first text baseline, not their top.
    var baselines = false

    /// An item as the arrangement sees it.
    struct Item: Equatable {
        let size: CGSize
        /// From the item's top.
        let baseline: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = arrange(items(subviews), width: proposal.width ?? .infinity)
        let used = frames.map(\.maxX).max() ?? 0
        return CGSize(
            // Centred lines are centred in the width on offer, so they take all of it.
            width: centred ? max(used, proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? used) : used,
            height: frames.map(\.maxY).max() ?? 0
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(items(subviews), width: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// Each item's frame, in order, for a container `width` wide.
    func arrange(_ items: [Item], width: CGFloat) -> [CGRect] {
        var lines: [[Item]] = []
        var lineWidth: CGFloat = 0
        for item in items {
            if lines.isEmpty || lineWidth + spacing + item.size.width > width {
                lines.append([item])
                lineWidth = item.size.width
            } else {
                lines[lines.count - 1].append(item)
                lineWidth += spacing + item.size.width
            }
        }

        var frames: [CGRect] = []
        var top: CGFloat = 0
        for line in lines {
            let used = line.map(\.size.width).reduce(0, +) + spacing * CGFloat(line.count - 1)
            var x = centred && width.isFinite ? max(0, (width - used) / 2) : 0
            let baseline = baselines ? line.map(\.baseline).max() ?? 0 : 0
            var bottom = top
            for item in line {
                let y = top + (baselines ? baseline - item.baseline : 0)
                frames.append(CGRect(origin: CGPoint(x: x, y: y), size: item.size))
                x += item.size.width + spacing
                bottom = max(bottom, y + item.size.height)
            }
            top = bottom + (lineSpacing ?? spacing)
        }
        return frames
    }

    private func items(_ subviews: Subviews) -> [Item] {
        subviews.map { subview in
            let dimensions = subview.dimensions(in: .unspecified)
            return Item(
                size: CGSize(width: dimensions.width, height: dimensions.height),
                baseline: dimensions[VerticalAlignment.firstTextBaseline]
            )
        }
    }
}
