import Foundation

/// R10: a centre, its strongest neighbours and the meetings behind them.
public struct GraphFocus: Sendable, Equatable {
    public struct Neighbour: Sendable, Equatable {
        public let node: GraphNode
        /// The link to the centre.
        public let link: GraphLink
        /// The meetings it shares with the centre, newest first.
        public let meetings: [UUID]

        public var shared: Int { link.meetings }
    }

    public let centre: GraphNode
    /// The `limit` strongest by shared meetings, ties by the node's rank; shown people first,
    /// then projects, then tags, each kind strongest first.
    public let neighbours: [Neighbour]
    /// The centre's meetings, newest first.
    public let meetings: [UUID]

    /// Nil when the graph has no node `centre`.
    public init?(_ graph: MeetingGraph, centre: String, limit: Int = 12) {
        guard let node = graph.nodes.first(where: { $0.id == centre }) else { return nil }
        let rank = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) })
        let byID = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })

        let strongest = graph.links
            .compactMap { link -> (link: GraphLink, other: String)? in
                link.a == centre ? (link, link.b) : link.b == centre ? (link, link.a) : nil
            }
            .sorted { ($1.link.meetings, rank[$0.other]!) < ($0.link.meetings, rank[$1.other]!) }
            .prefix(max(limit, 0))
        let kindOrder = Dictionary(uniqueKeysWithValues: NodeKind.allCases.enumerated().map { ($1, $0) })

        self.centre = node
        neighbours = strongest
            .map { Neighbour(node: byID[$0.other]!, link: $0.link, meetings: graph.meetings(shared: centre, $0.other)) }
            .enumerated()
            .sorted { (kindOrder[$0.element.node.kind]!, $0.offset) < (kindOrder[$1.element.node.kind]!, $1.offset) }
            .map(\.element)
        meetings = graph.meetings(of: centre)
    }
}
