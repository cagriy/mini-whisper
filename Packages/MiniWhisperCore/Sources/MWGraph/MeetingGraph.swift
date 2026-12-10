import Foundation
import MWNaming

public enum NodeKind: String, Sendable, Codable, CaseIterable {
    case person, project, tag
}

/// The People / Topics / Both switch (R8).
public enum NodeKinds: String, Sendable, Codable, CaseIterable {
    case people, topics, both

    public func shows(_ kind: NodeKind) -> Bool {
        switch self {
        case .people: kind == .person
        case .topics: kind != .person
        case .both: true
        }
    }
}

public struct GraphNode: Sendable, Equatable {
    /// `person:<uuid>`, `name:<folded name>`, `project:<lowercased name>` or `tag:<tag>`.
    public let id: String
    public let kind: NodeKind
    public let name: String
    /// The counted meetings that carry it.
    public let meetings: Int
    /// The newest of those meetings' starts.
    public let latest: Date

    public init(id: String, kind: NodeKind, name: String, meetings: Int, latest: Date) {
        self.id = id
        self.kind = kind
        self.name = name
        self.meetings = meetings
        self.latest = latest
    }
}

/// Two nodes sharing meetings; `a` is the lower id.
public struct GraphLink: Sendable, Equatable {
    public let a: String
    public let b: String
    /// The meetings both carry.
    public let meetings: Int

    public init(a: String, b: String, meetings: Int) {
        self.a = a
        self.b = b
        self.meetings = meetings
    }
}

/// Nodes and links from counted facets (R5, R7, R8), each in rank order (design §5 Data model ›
/// Order), with the meetings behind every node and link.
public struct MeetingGraph: Sendable, Equatable {
    public let nodes: [GraphNode]
    public let links: [GraphLink]
    /// Every facet the graph was built from, with or without a node.
    public let meetingCount: Int
    /// Newest first.
    private let meetingsByNode: [String: [UUID]]
    private let meetingsByLink: [Pair: [UUID]]

    private struct Pair: Hashable, Sendable {
        let a: String
        let b: String

        init(_ x: String, _ y: String) {
            (a, b) = x < y ? (x, y) : (y, x)
        }
    }

    /// The caller filters the facets (`MeetingFacet.counted`).
    public static func build(_ facets: [MeetingFacet], people: PersonIndex, kinds: NodeKinds) -> MeetingGraph {
        // Newest first, so a node's first meeting gives its latest start and its spelling, and
        // every meeting list is already in order.
        let facets = facets.sorted { ($0.start, $0.id.uuidString) > ($1.start, $1.id.uuidString) }
        var found: [String: (kind: NodeKind, name: String, latest: Date)] = [:]
        var meetingsByNode: [String: [UUID]] = [:]
        var meetingsByLink: [Pair: [UUID]] = [:]

        for facet in facets {
            let carried = nodes(of: facet, people: people, kinds: kinds)
            for (index, node) in carried.enumerated() {
                if found[node.id] == nil { found[node.id] = (node.kind, node.name, facet.start) }
                meetingsByNode[node.id, default: []].append(facet.id)
                for other in carried[(index + 1)...] {
                    meetingsByLink[Pair(node.id, other.id), default: []].append(facet.id)
                }
            }
        }

        let nodes = found.map { id, node in
            GraphNode(
                id: id, kind: node.kind, name: node.name,
                meetings: meetingsByNode[id, default: []].count, latest: node.latest
            )
        }
        let links = meetingsByLink.map { GraphLink(a: $0.key.a, b: $0.key.b, meetings: $0.value.count) }
        return MeetingGraph(
            nodes: nodes.map { ($0, NameFold.key($0.name)) }.sorted(by: ranks).map(\.0),
            links: links.sorted { ($1.meetings, $0.a, $0.b) < ($0.meetings, $1.a, $1.b) },
            meetingCount: facets.count,
            meetingsByNode: meetingsByNode,
            meetingsByLink: meetingsByLink
        )
    }

    /// Newest first.
    public func meetings(of node: String) -> [UUID] {
        meetingsByNode[node] ?? []
    }

    /// The meetings both nodes carry, newest first.
    public func meetings(shared a: String, _ b: String) -> [UUID] {
        meetingsByLink[Pair(a, b)] ?? []
    }

    /// The facet's distinct nodes of the shown kinds.
    private static func nodes(
        of facet: MeetingFacet, people: PersonIndex, kinds: NodeKinds
    ) -> [(id: String, kind: NodeKind, name: String)] {
        var nodes: [(id: String, kind: NodeKind, name: String)] = []
        func add(_ id: String, _ kind: NodeKind, _ name: String) {
            guard kinds.shows(kind), !nodes.contains(where: { $0.id == id }) else { return }
            nodes.append((id, kind, name))
        }
        for speaker in facet.speakers {
            guard let key = people.key(for: speaker) else { continue }
            add(key.id, .person, people.name(of: key) ?? speaker.name.trimmingCharacters(in: .whitespaces))
        }
        if let project = facet.project, !project.isEmpty {
            add("project:\(project.lowercased())", .project, project)
        }
        for tag in facet.tags where !tag.isEmpty {
            add("tag:\(tag)", .tag, tag)
        }
        return nodes
    }

    /// Meetings, falling; the latest start, newest first; the folded name; the id.
    private static func ranks(_ x: (GraphNode, String), _ y: (GraphNode, String)) -> Bool {
        let (a, b) = (x.0, y.0)
        if a.meetings != b.meetings { return a.meetings > b.meetings }
        if a.latest != b.latest { return a.latest > b.latest }
        return (x.1, a.id) < (y.1, b.id)
    }
}
