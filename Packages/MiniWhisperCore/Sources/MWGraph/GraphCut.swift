import Foundation

/// R9: the whole view's nodes and links.
public enum GraphCut {
    /// The 12 leading people and the 12 leading topics in Both, the 24 leading nodes otherwise,
    /// both in rank order; the strongest links between them, at most 5 for every 4 nodes, plus each
    /// node's strongest link where the cap left it out, still strongest first.
    public static func whole(_ graph: MeetingGraph, kinds: NodeKinds) -> (nodes: [GraphNode], links: [GraphLink]) {
        var people = 0, topics = 0
        let nodes = graph.nodes.filter { node in
            guard kinds.shows(node.kind) else { return false }
            guard kinds == .both else {
                people += 1
                return people <= 24
            }
            if node.kind == .person {
                people += 1
                return people <= 12
            }
            topics += 1
            return topics <= 12
        }

        let drawn = Set(nodes.map(\.id))
        let candidates = graph.links.filter { drawn.contains($0.a) && drawn.contains($0.b) }
        let cap = 5 * nodes.count / 4
        var kept = Array(repeating: false, count: candidates.count)
        for index in candidates.indices.prefix(cap) { kept[index] = true }
        // Links are in rank order, so a node's first link is its strongest.
        var placed = Set<String>()
        for (index, link) in candidates.enumerated() {
            if placed.insert(link.a).inserted { kept[index] = true }
            if placed.insert(link.b).inserted { kept[index] = true }
        }
        let links = candidates.indices.filter { kept[$0] }.map { candidates[$0] }
        return (nodes, links)
    }
}
