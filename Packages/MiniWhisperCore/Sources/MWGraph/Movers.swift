import Foundation

/// A node whose share of meetings moved between the two 30-day windows (R15).
public struct Mover: Sendable, Equatable {
    public let id: String
    public let kind: NodeKind
    /// The spelling of its newest meeting in either window.
    public let name: String
    /// Its meetings ÷ the counted meetings, in the recent window.
    public let share: Double
    /// The same in the earlier window; 0 when it was absent.
    public let shareBefore: Double

    public init(id: String, kind: NodeKind, name: String, share: Double, shareBefore: Double) {
        self.id = id
        self.kind = kind
        self.name = name
        self.share = share
        self.shareBefore = shareBefore
    }
}

/// Rising and fading (R16): each list largest move first, ties in the graph's rank order.
public struct MoverList: Sendable, Equatable {
    public let rising: [Mover]
    public let fading: [Mover]

    public init(rising: [Mover], fading: [Mover]) {
        self.rising = rising
        self.fading = fading
    }

    /// The panel is not drawn.
    public var isEmpty: Bool { rising.isEmpty && fading.isEmpty }
}

public enum Movers {
    /// Counted meetings each window needs before there is a list.
    public static let windowMinimum = 5
    /// Meetings across both windows a node needs.
    public static let nodeMinimum = 3
    /// Rows a list holds.
    public static let limit = 3

    /// The last 30 local days against the 30 before, over every kind, whatever the range and
    /// the kinds switch show. `facets` are the counted ones (`MeetingFacet.counted`) of any range.
    /// Nil unless both windows hold `windowMinimum` meetings.
    public static func compute(
        _ facets: [MeetingFacet], people: PersonIndex, now: Date, calendar: Calendar
    ) -> MoverList? {
        let recentWindow = GraphRange.recentWindow(now: now, calendar: calendar)
        let earlierWindow = GraphRange.earlierWindow(now: now, calendar: calendar)
        let recent = Set(facets.filter { recentWindow.contains($0.start) }.map(\.id))
        let earlier = Set(facets.filter { earlierWindow.contains($0.start) }.map(\.id))
        let (r, e) = (recent.count, earlier.count)
        guard r >= windowMinimum, e >= windowMinimum else { return nil }

        // One graph over both windows gives each node its newest name and the rank order.
        let graph = MeetingGraph.build(
            facets.filter { recent.contains($0.id) || earlier.contains($0.id) }, people: people, kinds: .both
        )
        // The move in points is 100 × gain ÷ (r × e), so integers compare it exactly:
        // a move of 10 points or more is 10 × |gain| ≥ r × e.
        var moved: [(gain: Int, rank: Int, mover: Mover)] = []
        for (rank, node) in graph.nodes.enumerated() where node.meetings >= nodeMinimum {
            let ids = graph.meetings(of: node.id)
            let (inRecent, inEarlier) = (ids.count(where: recent.contains), ids.count(where: earlier.contains))
            let gain = inRecent * e - inEarlier * r
            guard 10 * abs(gain) >= r * e else { continue }
            let mover = Mover(
                id: node.id, kind: node.kind, name: node.name,
                share: Double(inRecent) / Double(r), shareBefore: Double(inEarlier) / Double(e)
            )
            moved.append((gain, rank, mover))
        }

        func top(_ side: [(gain: Int, rank: Int, mover: Mover)]) -> [Mover] {
            side.sorted { (abs($1.gain), $0.rank) < (abs($0.gain), $1.rank) }.prefix(limit).map(\.mover)
        }
        return MoverList(rising: top(moved.filter { $0.gain > 0 }), fading: top(moved.filter { $0.gain < 0 }))
    }
}
