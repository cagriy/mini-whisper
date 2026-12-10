import Foundation
import Testing

import MWGraph
import MWTestSupport

@Suite struct GraphFocusTests {
    private typealias F = GraphFixtures

    private static let orla = F.speaker("Orla", id: 1)

    private func build(_ facets: [MeetingFacet]) -> MeetingGraph {
        MeetingGraph.build(facets, people: PersonIndex(people: []), kinds: .both)
    }

    /// `count` meetings of Orla with one neighbour.
    private func shared(_ count: Int, person: String? = nil, project: String? = nil, tag: String? = nil) -> [MeetingFacet] {
        (0..<count).map { _ in
            F.facet(
                speakers: [Self.orla] + (person.map { [F.speaker($0, id: 2)] } ?? []),
                project: project, tags: tag.map { [$0] } ?? []
            )
        }
    }

    @Test func anUnknownCentreIsNil() {
        let graph = build(shared(1, tag: "roadmap"))

        #expect(GraphFocus(graph, centre: "tag:pricing") == nil)
    }

    @Test func upToTwelveNeighboursStrongestFirstThenPeopleProjectsTags() throws {
        let graph = build(
            shared(14, tag: "roadmap") + shared(13, person: "Bryn") + shared(12, project: "Harbour")
                + shared(11, tag: "pricing") + shared(10, person: "Cato") + shared(9, project: "Lantern")
                + shared(8, tag: "hiring") + shared(7, person: "Dara") + shared(6, project: "Quarry")
                + shared(5, tag: "budget") + shared(4, person: "Esme") + shared(3, project: "Tidewater")
                + shared(2, tag: "offsite") + shared(1, person: "Fenn")
        )

        let focus = try #require(GraphFocus(graph, centre: "name:orla"))

        // The two weakest, a tag and a person, are left out though people and tags lead the order.
        #expect(focus.neighbours.map(\.node.id) == [
            "name:bryn", "name:cato", "name:dara", "name:esme",
            "project:harbour", "project:lantern", "project:quarry", "project:tidewater",
            "tag:roadmap", "tag:pricing", "tag:hiring", "tag:budget",
        ])
        #expect(focus.neighbours.map(\.shared) == [13, 10, 7, 4, 12, 9, 6, 3, 14, 11, 8, 5])
    }

    @Test func theLimitIsAParameter() throws {
        let graph = build(shared(3, tag: "roadmap") + shared(2, person: "Bryn") + shared(1, project: "Harbour"))

        let focus = try #require(GraphFocus(graph, centre: "name:orla", limit: 2))

        #expect(focus.neighbours.map(\.node.id) == ["name:bryn", "tag:roadmap"])
    }

    @Test func equalStrengthFallsBackToTheNodesRank() throws {
        // Both tags share one meeting with Orla; roadmap has another of its own, so it ranks higher.
        let graph = build(shared(1, tag: "pricing") + shared(1, tag: "roadmap") + [F.facet(tags: ["roadmap"])])

        let focus = try #require(GraphFocus(graph, centre: "name:orla", limit: 1))

        #expect(focus.neighbours.map(\.node.id) == ["tag:roadmap"])
    }

    @Test func eachNeighbourCarriesItsSharedMeetingsNewestFirst() throws {
        let (m1, m2, m3, m4) = (UUID(), UUID(), UUID(), UUID())
        let bryn = F.speaker("Bryn", id: 2)
        let graph = build([
            F.facet(id: m1, start: F.day(-1), speakers: [Self.orla, bryn], tags: ["roadmap"]),
            F.facet(id: m2, start: F.day(-3), speakers: [Self.orla, bryn]),
            F.facet(id: m3, start: F.day(-2), speakers: [Self.orla], tags: ["roadmap"]),
            F.facet(id: m4, start: F.day(-5), speakers: [bryn]),
        ])

        let focus = try #require(GraphFocus(graph, centre: "name:orla"))

        #expect(focus.centre.id == "name:orla")
        #expect(focus.centre.meetings == 3)
        #expect(focus.meetings == [m1, m3, m2])
        try #require(focus.neighbours.count == 2)
        let first = focus.neighbours[0], second = focus.neighbours[1]
        #expect(first.node.id == "name:bryn")
        #expect(first.node.meetings == 3)
        #expect(first.shared == 2)
        #expect(first.meetings == [m1, m2])
        #expect(first.link == GraphLink(a: "name:bryn", b: "name:orla", meetings: 2))
        #expect(second.node.id == "tag:roadmap")
        #expect(second.shared == 2)
        #expect(second.meetings == [m1, m3])
        #expect(second.link == GraphLink(a: "name:orla", b: "tag:roadmap", meetings: 2))
    }

    @Test func aCentreWithNoLinksHasNoNeighbours() throws {
        let only = UUID()
        let graph = build([F.facet(id: only, tags: ["roadmap"]), F.facet(speakers: [Self.orla])])

        let focus = try #require(GraphFocus(graph, centre: "tag:roadmap"))

        #expect(focus.neighbours.isEmpty)
        #expect(focus.meetings == [only])
    }
}
