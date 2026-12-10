import Foundation
import Testing

import MWGraph
import MWMeetings
import MWTestSupport

@Suite struct MeetingGraphTests {
    private typealias F = GraphFixtures

    private static let orla = F.person("Orla Fenwick", id: UUID(uuidString: "6F1C0D2E-1111-4A2B-9C3D-0123456789AB")!)
    private static let orlaID = "person:6f1c0d2e-1111-4a2b-9c3d-0123456789ab"
    private let people = PersonIndex(people: [Self.orla])

    private func build(_ facets: [MeetingFacet], kinds: NodeKinds = .both) -> MeetingGraph {
        MeetingGraph.build(facets, people: people, kinds: kinds)
    }

    private func node(_ graph: MeetingGraph, _ id: String) -> GraphNode? {
        graph.nodes.first { $0.id == id }
    }

    private func link(_ graph: MeetingGraph, _ a: String, _ b: String) -> GraphLink? {
        graph.links.first { $0.a == a && $0.b == b }
    }

    // MARK: Nodes and weights

    @Test func aNodesWeightIsTheMeetingsThatCarryIt() {
        let graph = build([
            F.facet(speakers: [F.speaker("Pip Ardent")], tags: ["roadmap"]),
            F.facet(speakers: [F.speaker("Pip Ardent", id: 1), F.speaker("pip ardent", id: 2)]),
            F.facet(tags: ["roadmap"]),
        ])

        #expect(node(graph, "name:pip ardent")?.meetings == 2)
        #expect(node(graph, "tag:roadmap")?.meetings == 2)
    }

    @Test func nodeKindsAndIds() {
        let graph = build([
            F.facet(speakers: [F.speaker("Orla", person: Self.orla.id), F.speaker("Pip Ardént", id: 2)],
                    project: "Harbour App", tags: ["roadmap"]),
        ])

        #expect(Set(graph.nodes.map(\.id)) == [Self.orlaID, "name:pip ardent", "project:harbour app", "tag:roadmap"])
        #expect(node(graph, Self.orlaID)?.kind == .person)
        #expect(node(graph, "name:pip ardent")?.kind == .person)
        #expect(node(graph, "project:harbour app")?.kind == .project)
        #expect(node(graph, "tag:roadmap")?.kind == .tag)
    }

    @Test func theUserAndUnnamedSpeakersMakeNoNode() {
        let graph = build([
            F.facet(speakers: [
                F.speaker("Wren", id: 0, isUser: true), F.speaker("Speaker 3", id: 3), F.speaker("", id: 4),
            ]),
        ])

        #expect(graph.nodes.isEmpty)
        #expect(graph.links.isEmpty)
    }

    @Test func aProjectAndATagOfTheSameTextAreTwoNodes() {
        let graph = build([F.facet(project: "Roadmap", tags: ["roadmap"])])

        #expect(Set(graph.nodes.map(\.id)) == ["project:roadmap", "tag:roadmap"])
        #expect(graph.links == [GraphLink(a: "project:roadmap", b: "tag:roadmap", meetings: 1)])
    }

    @Test func projectIdsAreLowercasedAndShowTheNewestSpelling() {
        let graph = build([
            F.facet(start: F.day(-5), project: "harbour app"),
            F.facet(start: F.day(-2), project: "Harbour App"),
            F.facet(start: F.day(-9), project: "HARBOUR APP"),
        ])

        #expect(graph.nodes.count == 1)
        #expect(node(graph, "project:harbour app")?.name == "Harbour App")
        #expect(node(graph, "project:harbour app")?.meetings == 3)
    }

    @Test func aNameNodeShowsTheSpellingOfItsNewestMeeting() {
        let graph = build([
            F.facet(start: F.day(-5), speakers: [F.speaker("pip ardent")]),
            F.facet(start: F.day(-2), speakers: [F.speaker("Pip Ardént")]),
            F.facet(start: F.day(-9), speakers: [F.speaker("PIP ARDENT")]),
        ])

        #expect(node(graph, "name:pip ardent")?.name == "Pip Ardént")
    }

    @Test func aPersonNodeShowsThePersonsCurrentName() {
        let graph = build([
            F.facet(start: F.day(-2), speakers: [F.speaker("Orla F.", person: Self.orla.id)]),
            F.facet(start: F.day(-5), speakers: [F.speaker("orla fenwick")]),
        ])

        #expect(graph.nodes.count == 1)
        #expect(node(graph, Self.orlaID)?.name == "Orla Fenwick")
        #expect(node(graph, Self.orlaID)?.meetings == 2)
    }

    @Test func aNodesLatestIsItsNewestMeetingsStart() {
        let graph = build([
            F.facet(start: F.day(-2), tags: ["roadmap"]),
            F.facet(start: F.day(-7), tags: ["roadmap"]),
        ])

        #expect(node(graph, "tag:roadmap")?.latest == F.day(-2))
    }

    // MARK: Links

    @Test func aLinksWeightIsTheMeetingsBothCarry() {
        let graph = build([
            F.facet(speakers: [F.speaker("Pip Ardent")], tags: ["roadmap"]),
            F.facet(speakers: [F.speaker("Pip Ardent")], tags: ["roadmap"]),
            F.facet(speakers: [F.speaker("Pip Ardent")]),
        ])

        #expect(graph.links == [GraphLink(a: "name:pip ardent", b: "tag:roadmap", meetings: 2)])
    }

    @Test func everyPairKindIsLinkedAProjectWithItsTagsIncluded() {
        let graph = build([
            F.facet(speakers: [F.speaker("Orla", person: Self.orla.id), F.speaker("Pip Ardent", id: 2)],
                    project: "Harbour app", tags: ["roadmap"]),
        ])
        let pip = "name:pip ardent", project = "project:harbour app", tag = "tag:roadmap"

        #expect(graph.links.count == 6)
        #expect(link(graph, pip, Self.orlaID)?.meetings == 1)  // person–person
        #expect(link(graph, pip, project)?.meetings == 1)  // person–topic
        #expect(link(graph, Self.orlaID, tag)?.meetings == 1)  // person–topic
        #expect(link(graph, project, tag)?.meetings == 1)  // a project with its tag
    }

    @Test func tagsOfOneMeetingAreLinked() {
        let graph = build([F.facet(tags: ["roadmap", "pricing"])])

        #expect(graph.links == [GraphLink(a: "tag:pricing", b: "tag:roadmap", meetings: 1)])
    }

    @Test func aLinkNamesTheLowerIdFirst() {
        let graph = build([F.facet(speakers: [F.speaker("Zed Quill")], tags: ["alpha"])])

        #expect(graph.links == [GraphLink(a: "name:zed quill", b: "tag:alpha", meetings: 1)])
    }

    @Test func aMeetingWithPeopleAndNoTopicsAddsNoCrossKindLink() {
        let graph = build([
            F.facet(speakers: [F.speaker("Pip Ardent")]),
            F.facet(tags: ["roadmap"]),
        ])

        #expect(graph.nodes.count == 2)
        #expect(graph.links.isEmpty)
    }

    // MARK: Kinds

    private var mixed: [MeetingFacet] {
        [
            F.facet(speakers: [F.speaker("Pip Ardent"), F.speaker("Tamsin Rook", id: 2)],
                    project: "Harbour app", tags: ["roadmap"]),
        ]
    }

    @Test func peopleKeepsPersonNodesAndTheirLinks() {
        let graph = build(mixed, kinds: .people)

        #expect(graph.nodes.map(\.kind) == [.person, .person])
        #expect(graph.links == [GraphLink(a: "name:pip ardent", b: "name:tamsin rook", meetings: 1)])
    }

    @Test func topicsKeepsProjectsAndTagsAndTheirLinks() {
        let graph = build(mixed, kinds: .topics)

        #expect(Set(graph.nodes.map(\.kind)) == [.project, .tag])
        #expect(graph.links == [GraphLink(a: "project:harbour app", b: "tag:roadmap", meetings: 1)])
    }

    @Test func bothKeepsEverything() {
        let graph = build(mixed, kinds: .both)

        #expect(graph.nodes.count == 4)
        #expect(graph.links.count == 6)
    }

    @Test func kindsSayWhichNodeKindsTheyShow() {
        #expect(NodeKinds.people.shows(.person))
        #expect(!NodeKinds.people.shows(.project) && !NodeKinds.people.shows(.tag))
        #expect(!NodeKinds.topics.shows(.person) && NodeKinds.topics.shows(.project) && NodeKinds.topics.shows(.tag))
        #expect(NodeKinds.both.shows(.person) && NodeKinds.both.shows(.project) && NodeKinds.both.shows(.tag))
        #expect(NodeKinds.allCases.map(\.rawValue) == ["people", "topics", "both"])
        #expect(NodeKind.allCases.map(\.rawValue) == ["person", "project", "tag"])
    }

    // MARK: Order

    @Test func nodesRankByMeetingsFirst() {
        let graph = build([
            F.facet(tags: ["one"]),
            F.facet(tags: ["two"]), F.facet(tags: ["two"]),
            F.facet(tags: ["three"]), F.facet(tags: ["three"]), F.facet(tags: ["three"]),
        ])

        #expect(graph.nodes.map(\.id) == ["tag:three", "tag:two", "tag:one"])
    }

    @Test func equalMeetingsRankByTheLatestStartNewestFirst() {
        let graph = build([
            F.facet(start: F.day(-9), tags: ["older"]),
            F.facet(start: F.day(-3), tags: ["newer"]),
        ])

        #expect(graph.nodes.map(\.id) == ["tag:newer", "tag:older"])
    }

    @Test func thenByTheFoldedName() {
        // "Ábel" folds before "zed"; its raw spelling sorts after.
        let graph = build([
            F.facet(speakers: [F.speaker("Zed Quill"), F.speaker("Ábel Moss", id: 2)], tags: ["beta", "alpha"]),
        ])

        #expect(graph.nodes.map(\.id) == ["name:abel moss", "tag:alpha", "tag:beta", "name:zed quill"])
    }

    @Test func thenByTheId() {
        let graph = build([F.facet(project: "Roadmap", tags: ["roadmap"])])

        #expect(graph.nodes.map(\.id) == ["project:roadmap", "tag:roadmap"])
    }

    @Test func linksRankByMeetingsThenTheLowerIdThenTheHigherId() {
        let graph = build([
            F.facet(tags: ["c", "d"]), F.facet(tags: ["c", "d"]),
            F.facet(tags: ["b", "e"]),
            F.facet(tags: ["a", "f"]),
            F.facet(tags: ["a", "e"]),
        ])

        #expect(graph.links.map { "\($0.a)-\($0.b)" } == ["tag:c-tag:d", "tag:a-tag:e", "tag:a-tag:f", "tag:b-tag:e"])
    }

    @Test func theInputOrderDoesNotChangeTheGraph() {
        let facets = [
            F.facet(start: F.day(-4), speakers: [F.speaker("Pip Ardent")], tags: ["roadmap"]),
            F.facet(start: F.day(-1), speakers: [F.speaker("PIP ardent")], project: "Harbour app"),
            F.facet(start: F.day(-8), tags: ["roadmap", "pricing"]),
        ]

        #expect(build(facets) == build(facets.reversed()))
    }

    // MARK: Meetings behind nodes and links

    @Test func meetingsOfANodeAreNewestFirst() {
        let old = F.facet(start: F.day(-9), tags: ["roadmap"])
        let new = F.facet(start: F.day(-1), tags: ["roadmap"])
        let middle = F.facet(start: F.day(-4), tags: ["roadmap"])

        let graph = build([old, new, middle])

        #expect(graph.meetings(of: "tag:roadmap") == [new.id, middle.id, old.id])
        #expect(graph.meetings(of: "tag:unknown").isEmpty)
    }

    @Test func meetingsSharedByTwoNodesAreNewestFirstInEitherOrder() {
        let old = F.facet(start: F.day(-9), speakers: [F.speaker("Pip Ardent")], tags: ["roadmap"])
        let new = F.facet(start: F.day(-1), speakers: [F.speaker("Pip Ardent")], tags: ["roadmap"])
        let alone = F.facet(start: F.day(-3), speakers: [F.speaker("Pip Ardent")])

        let graph = build([old, alone, new])

        #expect(graph.meetings(shared: "name:pip ardent", "tag:roadmap") == [new.id, old.id])
        #expect(graph.meetings(shared: "tag:roadmap", "name:pip ardent") == [new.id, old.id])
        #expect(graph.meetings(shared: "tag:roadmap", "tag:unknown").isEmpty)
    }

    @Test func meetingCountIsEveryFacetGivenEvenOneWithoutNodes() {
        let graph = build([
            F.facet(tags: ["roadmap"]),
            F.facet(speakers: [F.speaker("Wren", id: 0, isUser: true)]),
            F.facet(speakers: [F.speaker("Pip Ardent")]),
        ], kinds: .topics)

        #expect(graph.meetingCount == 3)
    }

    @Test func noFacetsMakeAnEmptyGraph() {
        let graph = build([])

        #expect(graph.nodes.isEmpty && graph.links.isEmpty && graph.meetingCount == 0)
    }
}
