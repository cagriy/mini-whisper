import Foundation
import Testing

import MWGraph
import MWMeetings
import MWTestSupport
import MWVoices

@Suite struct GraphQueryTests {
    private typealias F = GraphFixtures

    private static let orlaID = UUID(uuidString: "6F1C0000-0000-4000-8000-000000000001")!
    private static let first = UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!
    private static let second = UUID(uuidString: "A2000000-0000-4000-8000-000000000002")!
    private static let old = UUID(uuidString: "A4000000-0000-4000-8000-000000000004")!
    private static let orlaNode = "person:6f1c0000-0000-4000-8000-000000000001"

    private let people = [F.person("Orla", id: orlaID)]
    private let orla = F.speaker("Orla", id: 1, person: orlaID)
    private let wren = F.speaker("Wren", id: 0, isUser: true)

    /// Two counted meetings in the last 90 days and one 120 days ago; a 30 s meeting, an
    /// unfinished one and a test call, none of them counted.
    private func library(unreadable: Set<UUID> = []) -> GraphLibrary {
        GraphLibrary([
            F.stored(id: Self.first, start: F.day(-1), speakers: [wren, orla], project: "Harbour app", tags: ["roadmap"]),
            F.stored(id: Self.second, start: F.day(-10), speakers: [wren, orla], tags: ["roadmap"]),
            F.stored(id: Self.old, start: F.day(-120), speakers: [F.speaker("Bram", id: 2)]),
            F.stored(start: F.day(-2), duration: 30, speakers: [orla], project: "Harbour app"),
            F.stored(start: F.day(-3), ended: false, speakers: [orla], tags: ["roadmap"]),
            F.stored(start: F.day(-4), speakers: [orla], tags: ["roadmap"], testCall: true),
        ], unreadable: unreadable)
    }

    private func run(
        _ library: GraphLibrary, range: GraphRange = .all, focus: String? = nil
    ) -> Result<GraphAnswer, GraphQueryError> {
        GraphQuery.run(reader: library, people: people, range: range, focus: focus, now: F.now, calendar: F.calendar)
    }

    private func json(_ result: Result<GraphAnswer, GraphQueryError>) throws -> String {
        String(decoding: try MeetingCoding.encoder().encode(try result.get()), as: UTF8.self)
    }

    private func message(_ result: Result<GraphAnswer, GraphQueryError>) -> String? {
        guard case .failure(let error) = result else { return nil }
        return error.localizedDescription
    }

    // MARK: The whole graph

    @Test func theAnswerEncodesAsTheDesignShows() throws {
        let orla = Self.orlaNode
        #expect(try json(run(library(), range: .last90Days)) == """
            {"links":[{"a":"\(orla)","b":"tag:roadmap","meetings":2},\
            {"a":"\(orla)","b":"project:harbour app","meetings":1},\
            {"a":"project:harbour app","b":"tag:roadmap","meetings":1}],\
            "meetings":2,"movers":{"fading":[],"rising":[]},\
            "nodes":[{"id":"\(orla)","kind":"person","meetings":2,"name":"Orla"},\
            {"id":"tag:roadmap","kind":"tag","meetings":2,"name":"roadmap"},\
            {"id":"project:harbour app","kind":"project","meetings":1,"name":"Harbour app"}],\
            "range":"90d","since":"2027-06-21T00:00:00Z"}
            """)
    }

    @Test func sinceIsAbsentForAllTime() throws {
        let text = try json(run(library()))

        #expect(!text.contains("since"))
        #expect(text.contains(#""range":"all""#))
        #expect(text.contains(#""meetings":3,"#))
        #expect(text.contains(#"{"id":"name:bram","kind":"person","meetings":1,"name":"Bram"}"#))
    }

    @Test func sinceIsTheRangesStartForTwelveMonths() throws {
        let text = try json(run(library(), range: .last12Months))

        #expect(text.contains(#""range":"12m","since":"2026-09-18T00:00:00Z"}"#))
        #expect(text.contains(#""meetings":2,"#))
    }

    @Test func anUnreadableMeetingIsSkipped() throws {
        let answer = try run(library(unreadable: [Self.second]), range: .last90Days).get()

        #expect(answer.meetings == 1)
        #expect(answer.nodes.map(\.meetings) == [1, 1, 1])
    }

    @Test func anUnreadableIndexIsAnError() {
        let result = run(GraphLibrary([], indexFails: true))

        #expect(message(result)?.hasPrefix("could not read the meetings index: ") == true)
    }

    // MARK: Movers

    @Test func moversCarryTheirSharesToTwoDecimals() throws {
        // Recent window: 6 meetings, 2 on pricing. Earlier window: 7 meetings, 1 on pricing.
        let recent = (0..<6).map { F.stored(start: F.day(-$0), tags: $0 < 2 ? ["pricing"] : []) }
        let earlier = (0..<7).map { F.stored(start: F.day(-30 - $0), tags: $0 < 1 ? ["pricing"] : []) }

        let text = try json(run(GraphLibrary(recent + earlier), range: .last90Days))

        #expect(text.contains("""
            "movers":{"fading":[],"rising":[{"id":"tag:pricing","kind":"tag","name":"pricing","share":0.33,"shareBefore":0.14}]}
            """))
    }

    // MARK: The link cap

    @Test func moreThan2000LinksKeepTheStrongestAndCountTheRest() throws {
        // 65 named speakers in one meeting make 2,080 links; a second meeting makes one of them the strongest.
        let guests = (1...65).map { F.speaker(String(format: "Guest %02d", $0), id: $0) }
        let answer = try run(GraphLibrary([
            F.stored(start: F.day(-1), speakers: guests),
            F.stored(start: F.day(-2), speakers: [guests[63], guests[64]]),
        ])).get()

        #expect(answer.links.count == GraphQuery.linkLimit)
        #expect(answer.links.first.map { [$0.a, $0.b, "\($0.meetings)"] } == ["name:guest 64", "name:guest 65", "2"])
        #expect(answer.linksOmitted == 80)
        #expect(try json(.success(answer)).contains(#""linksOmitted":80,"#))
        #expect(answer.nodes.count == 65)
    }

    @Test func noLinksOmittedWhenAllFit() throws {
        #expect(try run(library()).get().linksOmitted == nil)
    }

    // MARK: Focus

    @Test func focusByIDGivesTheCentreItsNeighboursAndTheMeetingsBehindThem() throws {
        let (orla, first, second) = (Self.orlaNode, Self.first.uuidString, Self.second.uuidString)
        #expect(try json(run(library(), focus: orla)) == """
            {"focus":{"id":"\(orla)","meetingIDs":["\(first)","\(second)"]},\
            "links":[{"a":"\(orla)","b":"tag:roadmap","meetingIDs":["\(first)","\(second)"],"meetings":2},\
            {"a":"\(orla)","b":"project:harbour app","meetingIDs":["\(first)"],"meetings":1}],\
            "meetings":3,"movers":{"fading":[],"rising":[]},\
            "nodes":[{"id":"\(orla)","kind":"person","meetings":2,"name":"Orla"},\
            {"id":"tag:roadmap","kind":"tag","meetings":2,"name":"roadmap"},\
            {"id":"project:harbour app","kind":"project","meetings":1,"name":"Harbour app"}],\
            "range":"all"}
            """)
    }

    @Test func theCentreComesFirstWhateverItsRank() throws {
        let answer = try run(library(), focus: "project:harbour app").get()

        #expect(answer.nodes.map(\.id) == ["project:harbour app", Self.orlaNode, "tag:roadmap"])
        #expect(answer.links.map(\.b) == ["project:harbour app", "tag:roadmap"])
        #expect(answer.focus?.meetingIDs == [Self.first])
    }

    @Test func focusByFoldedNameMatchesTheSameNode() throws {
        let byID = try run(library(), focus: Self.orlaNode).get()

        #expect(try run(library(), focus: "ÓRLA").get() == byID)
        #expect(try run(library(), focus: "  orla ").get() == byID)
        #expect(try run(library(), focus: "HARBOUR APP").get().focus?.id == "project:harbour app")
    }

    @Test func aFocusMatchingNothingInTheRangeIsAnError() {
        #expect(message(run(library(), range: .last90Days, focus: "Bram"))
            == #"no person, project or tag named "Bram" in this range"#)
        #expect(message(run(library(), focus: "tag:pricing"))
            == #"no person, project or tag named "tag:pricing" in this range"#)
    }

    @Test func aFocusNamingSeveralNodesListsTheirIDs() throws {
        let shared = GraphLibrary([F.stored(start: F.day(-1), project: "Roadmap", tags: ["roadmap"])])

        #expect(message(run(shared, focus: "ROADMAP"))
            == #""ROADMAP" names 2 nodes: project:roadmap, tag:roadmap; pass one of the ids"#)
        #expect(try run(shared, focus: "tag:roadmap").get().focus?.id == "tag:roadmap")
    }
}
