import Foundation
import MWMeetings
import MWNaming
import MWVoices

/// The agent's answer (R30, R31), encoded with `MeetingCoding.encoder()`.
public struct GraphAnswer: Encodable, Sendable, Equatable {
    public struct Node: Encodable, Sendable, Equatable {
        public let id: String
        public let kind: NodeKind
        public let name: String
        public let meetings: Int
    }

    public struct Link: Encodable, Sendable, Equatable {
        public let a: String
        public let b: String
        public let meetings: Int
        /// With a focus only: the meetings behind the link, newest first.
        public let meetingIDs: [UUID]?
    }

    public struct Mover: Encodable, Sendable, Equatable {
        public let id: String
        public let kind: NodeKind
        public let name: String
        public let share: Double
        public let shareBefore: Double
    }

    public struct Movers: Encodable, Sendable, Equatable {
        public let rising: [Mover]
        public let fading: [Mover]
    }

    public struct Focus: Encodable, Sendable, Equatable {
        public let id: String
        /// The centre's meetings, newest first.
        public let meetingIDs: [UUID]
    }

    public let range: GraphRange
    /// The range's start; nil for all time.
    public let since: Date?
    /// The counted meetings in the range.
    public let meetings: Int
    public let nodes: [Node]
    public let links: [Link]
    /// Links left out beyond `GraphQuery.linkLimit`; nil when none were.
    public let linksOmitted: Int?
    public let movers: Movers
    public let focus: Focus?
}

public enum GraphQueryError: Error, Equatable, Sendable, LocalizedError {
    case unreadable(String)
    case noMatch(String)
    case ambiguous(String, ids: [String])

    public var errorDescription: String? {
        switch self {
        case .unreadable(let reason): "could not read the meetings index: \(reason)"
        case .noMatch(let text): "no person, project or tag named \"\(text)\" in this range"
        case .ambiguous(let text, let ids):
            "\"\(text)\" names \(ids.count) nodes: \(ids.joined(separator: ", ")); pass one of the ids"
        }
    }
}

/// Reads every kept `meeting.json` once a call; no cache (design §5 Control flow › Agent).
public enum GraphQuery {
    /// The most links an answer holds.
    public static let linkLimit = 2000

    /// With `focus` (a node id, else a name folded by `NameFold.key`), the centre, every
    /// neighbour and only the centre's links; else every node and link in the range.
    public static func run(
        reader: any MeetingReading, people: [Person], range: GraphRange, focus: String?,
        now: Date, calendar: Calendar
    ) -> Result<GraphAnswer, GraphQueryError> {
        let entries: [IndexEntry]
        do {
            entries = try reader.index()
        } catch {
            return .failure(.unreadable(error.localizedDescription))
        }
        // Each meeting.json decides, not its index row (plan decision 7); an unreadable one is left out.
        let facets = entries.compactMap { try? reader.meeting($0.id) }.compactMap(MeetingFacet.init(meeting:))
        let index = PersonIndex(people: people)
        let graph = MeetingGraph.build(
            MeetingFacet.counted(facets, in: range, now: now, calendar: calendar), people: index, kinds: .both
        )
        // The range does not change the movers (R15).
        let movers = Movers.compute(
            MeetingFacet.counted(facets, in: .all, now: now, calendar: calendar),
            people: index, now: now, calendar: calendar
        )
        var centre: GraphNode?
        if let focus {
            switch node(named: focus, in: graph) {
            case .success(let node): centre = node
            case .failure(let error): return .failure(error)
            }
        }

        let candidates = centre.map { centre in graph.links.filter { $0.a == centre.id || $0.b == centre.id } }
            ?? graph.links
        let links = candidates.prefix(linkLimit)
        let nodes = centre.map { centre in
            let neighbours = Set(links.map { $0.a == centre.id ? $0.b : $0.a })
            return [centre] + graph.nodes.filter { neighbours.contains($0.id) }
        } ?? graph.nodes

        return .success(GraphAnswer(
            range: range, since: range.start(now: now, calendar: calendar), meetings: graph.meetingCount,
            nodes: nodes.map { .init(id: $0.id, kind: $0.kind, name: $0.name, meetings: $0.meetings) },
            links: links.map { link in
                .init(
                    a: link.a, b: link.b, meetings: link.meetings,
                    meetingIDs: centre == nil ? nil : graph.meetings(shared: link.a, link.b)
                )
            },
            linksOmitted: candidates.count > links.count ? candidates.count - links.count : nil,
            movers: .init(rising: movers?.rising.map(row) ?? [], fading: movers?.fading.map(row) ?? []),
            focus: centre.map { .init(id: $0.id, meetingIDs: graph.meetings(of: $0.id)) }
        ))
    }

    /// A node id first; else every node whose folded name is the argument's.
    private static func node(named text: String, in graph: MeetingGraph) -> Result<GraphNode, GraphQueryError> {
        if let node = graph.nodes.first(where: { $0.id == text }) { return .success(node) }
        let key = NameFold.key(text)
        let matches = graph.nodes.filter { NameFold.key($0.name) == key }
        switch matches.count {
        case 0: return .failure(.noMatch(text))
        case 1: return .success(matches[0])
        default: return .failure(.ambiguous(text, ids: matches.map(\.id)))
        }
    }

    /// Shares to two decimals, as the design's answer shows them.
    private static func row(_ mover: Mover) -> GraphAnswer.Mover {
        func rounded(_ share: Double) -> Double { (share * 100).rounded() / 100 }
        return .init(
            id: mover.id, kind: mover.kind, name: mover.name,
            share: rounded(mover.share), shareBefore: rounded(mover.shareBefore)
        )
    }
}
