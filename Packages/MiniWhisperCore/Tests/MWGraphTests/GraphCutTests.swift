import Foundation
import Testing

import MWGraph
import MWTestSupport

@Suite struct GraphCutTests {
    private typealias F = GraphFixtures

    private func build(_ facets: [MeetingFacet], kinds: NodeKinds) -> MeetingGraph {
        MeetingGraph.build(facets, people: PersonIndex(people: []), kinds: kinds)
    }

    /// "Member 01" … : one meeting each on day −k, so member 1 leads.
    private func members(_ count: Int, tags: [String] = []) -> [MeetingFacet] {
        (1...count).map { F.facet(start: F.day(-$0), speakers: [F.speaker(Self.member($0))], tags: tags) }
    }

    private static func member(_ k: Int) -> String {
        "Member \(k < 10 ? "0" : "")\(k)"
    }

    private static func memberID(_ k: Int) -> String {
        "name:\(member(k).lowercased())"
    }

    /// Topics alternate between projects and tags, one meeting each on day −k.
    private func topics(_ count: Int) -> [MeetingFacet] {
        (1...count).map { k in
            k.isMultiple(of: 2)
                ? F.facet(start: F.day(-k), project: "Venture \(k)")
                : F.facet(start: F.day(-k), tags: ["theme \(k)"])
        }
    }

    private func meeting(_ names: String...) -> MeetingFacet {
        F.facet(speakers: names.enumerated().map { F.speaker($0.element, id: $0.offset + 1) })
    }

    // MARK: Nodes

    @Test func bothDrawsTheTwelveLeadingPeopleAndTheTwelveLeadingTopicsInRankOrder() {
        let graph = build(members(15) + topics(15), kinds: .both)

        let cut = GraphCut.whole(graph, kinds: .both)

        let people = graph.nodes.filter { $0.kind == .person }.prefix(12)
        let topics = graph.nodes.filter { $0.kind != .person }.prefix(12)
        #expect(cut.nodes.count == 24)
        #expect(Set(cut.nodes.map(\.id)) == Set((people + topics).map(\.id)))
        #expect(Set(people.map(\.id)) == Set((1...12).map(Self.memberID)))
        #expect(topics.contains { $0.kind == .project } && topics.contains { $0.kind == .tag })
        #expect(cut.nodes == graph.nodes.filter { node in cut.nodes.contains { $0.id == node.id } })
    }

    @Test func bothDoesNotFillOneKindsShortfallWithTheOther() {
        let graph = build(members(3) + topics(20), kinds: .both)

        let cut = GraphCut.whole(graph, kinds: .both)

        #expect(cut.nodes.filter { $0.kind == .person }.count == 3)
        #expect(cut.nodes.filter { $0.kind != .person }.count == 12)
    }

    @Test func peopleDrawsTheTwentyFourLeadingNodes() {
        let graph = build(members(30), kinds: .people)

        let cut = GraphCut.whole(graph, kinds: .people)

        #expect(cut.nodes == Array(graph.nodes.prefix(24)))
        #expect(cut.nodes.map(\.id) == (1...24).map(Self.memberID))
    }

    @Test func topicsDrawsTheTwentyFourLeadingNodes() {
        let graph = build(topics(30), kinds: .topics)

        let cut = GraphCut.whole(graph, kinds: .topics)

        #expect(cut.nodes == Array(graph.nodes.prefix(24)))
    }

    @Test func aGraphBuiltWithBothIsCutToTheShownKinds() {
        let graph = build(members(5) + topics(5), kinds: .both)

        #expect(GraphCut.whole(graph, kinds: .people).nodes.allSatisfy { $0.kind == .person })
        #expect(GraphCut.whole(graph, kinds: .people).nodes.count == 5)
        #expect(GraphCut.whole(graph, kinds: .topics).nodes.allSatisfy { $0.kind != .person })
    }

    @Test func fewerNodesThanTheCutDrawsThemAll() {
        let graph = build(members(4) + topics(3), kinds: .both)

        let cut = GraphCut.whole(graph, kinds: .both)

        #expect(cut.nodes == graph.nodes)
    }

    @Test func anEmptyGraphCutsToNothing() {
        let cut = GraphCut.whole(build([], kinds: .both), kinds: .both)

        #expect(cut.nodes.isEmpty)
        #expect(cut.links.isEmpty)
    }

    // MARK: Links

    @Test func linksJoinOnlyDrawnNodes() {
        // Thirteen members each meet once under one tag; the thirteenth is not drawn.
        let graph = build(members(13, tags: ["roadmap"]), kinds: .both)

        let cut = GraphCut.whole(graph, kinds: .both)

        #expect(!cut.nodes.contains { $0.id == Self.memberID(13) })
        #expect(cut.links.count == 12)
        #expect(!cut.links.contains { $0.a == Self.memberID(13) || $0.b == Self.memberID(13) })
        let drawn = Set(cut.nodes.map(\.id))
        #expect(cut.links.allSatisfy { drawn.contains($0.a) && drawn.contains($0.b) })
    }

    @Test func linksAreTheStrongestFirstAtMostFiveForEveryFourNodesRoundedDown() {
        // Six people in one meeting: fifteen links. Two pairs meet again, so they lead.
        let graph = build(
            [meeting("Ansel", "Bryn", "Cato", "Dara", "Esme", "Fenn"),
             meeting("Esme", "Fenn"), meeting("Esme", "Fenn"), meeting("Cato", "Dara")],
            kinds: .people
        )
        #expect(graph.links.count == 15)

        let cut = GraphCut.whole(graph, kinds: .people)

        // 5 × 6 / 4 = 7.5, so 7, and every node's strongest link is among them.
        #expect(cut.links == Array(graph.links.prefix(7)))
        #expect(cut.links.prefix(2) == [
            GraphLink(a: "name:esme", b: "name:fenn", meetings: 3),
            GraphLink(a: "name:cato", b: "name:dara", meetings: 2),
        ])
    }

    @Test func everyDrawnNodeKeepsItsStrongestLinkPastTheCap() {
        // Five people meet three times: ten links of 3, the whole cap of 5 × 8 / 4 = 10.
        let graph = build(
            (0..<3).map { _ in meeting("Ansel", "Bryn", "Cato", "Dara", "Esme") }
                + [meeting("Fenn", "Gale"), meeting("Fenn", "Hollis"), meeting("Gale", "Hollis")],
            kinds: .people
        )
        #expect(graph.nodes.count == 8)
        #expect(graph.links.count == 13)

        let cut = GraphCut.whole(graph, kinds: .people)

        // Fenn and Gale keep Fenn–Gale and Hollis keeps Fenn–Hollis; Gale–Hollis is no one's strongest.
        #expect(cut.links.count == 12)
        #expect(Array(cut.links.prefix(10)) == Array(graph.links.prefix(10)))
        #expect(cut.links.suffix(2) == [
            GraphLink(a: "name:fenn", b: "name:gale", meetings: 1),
            GraphLink(a: "name:fenn", b: "name:hollis", meetings: 1),
        ])
        #expect(!cut.links.contains { $0.a == "name:gale" && $0.b == "name:hollis" })
    }
}
