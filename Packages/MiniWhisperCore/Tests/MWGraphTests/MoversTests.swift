import Foundation
import Testing

import MWGraph
import MWTestSupport
import MWVoices

@Suite struct MoversTests {
    private typealias F = GraphFixtures

    private func compute(_ facets: [MeetingFacet], people: [Person] = []) -> MoverList? {
        Movers.compute(facets, people: PersonIndex(people: people), now: F.now, calendar: F.calendar)
    }

    /// `count` meetings in the last 30 days, each carrying `tags`.
    private func recent(_ count: Int, tags: [String] = [], project: String? = nil) -> [MeetingFacet] {
        (0..<count).map { F.facet(start: F.day(-($0 % 30)), project: project, tags: tags) }
    }

    /// `count` meetings in the 30 days before, each carrying `tags`.
    private func earlier(_ count: Int, tags: [String] = [], project: String? = nil) -> [MeetingFacet] {
        (0..<count).map { F.facet(start: F.day(-30 - ($0 % 30)), project: project, tags: tags) }
    }

    // MARK: Share

    @Test func shareIsTheNodesMeetingsOverTheWindowsCountedMeetings() throws {
        let list = try #require(compute(recent(3, tags: ["pricing"]) + recent(2) + earlier(1, tags: ["pricing"]) + earlier(4)))

        let mover = try #require(list.rising.first)
        #expect(mover == Mover(id: "tag:pricing", kind: .tag, name: "pricing", share: 3.0 / 5.0, shareBefore: 1.0 / 5.0))
        #expect(list.fading.isEmpty)
    }

    @Test func aNodeAbsentFromTheEarlierWindowHadNoShare() throws {
        let list = try #require(compute(recent(3, tags: ["pricing"]) + recent(2) + earlier(5)))

        #expect(list.rising.map(\.shareBefore) == [0])
        #expect(list.rising.map(\.share) == [0.6])
    }

    // MARK: Window minimum

    @Test func nilWhenTheRecentWindowHoldsFourMeetings() {
        #expect(compute(recent(3, tags: ["pricing"]) + recent(1) + earlier(5)) == nil)
    }

    @Test func nilWhenTheEarlierWindowHoldsFourMeetings() {
        #expect(compute(recent(3, tags: ["pricing"]) + recent(2) + earlier(4)) == nil)
    }

    @Test func aListWhenBothWindowsHoldFive() {
        #expect(compute(recent(3, tags: ["pricing"]) + recent(2) + earlier(5))?.rising.count == 1)
    }

    @Test func anEmptyListWhenNothingQualifies() throws {
        let list = try #require(compute(recent(5) + earlier(5)))

        #expect(list.rising.isEmpty && list.fading.isEmpty)
        #expect(list.isEmpty)
    }

    // MARK: Qualifying

    @Test func twoMeetingsAcrossBothWindowsAreLeftOutAndThreeQualify() throws {
        let two = try #require(compute(recent(2, tags: ["pricing"]) + recent(3) + earlier(5)))
        #expect(two.isEmpty)

        let three = try #require(compute(recent(2, tags: ["pricing"]) + recent(3) + earlier(1, tags: ["pricing"]) + earlier(9)))
        // 2/5 against 1/10: 30 points.
        #expect(three.rising.map(\.id) == ["tag:pricing"])
    }

    @Test func aRiseOfJustUnderTenPointsIsLeftOut() throws {
        // 7/8 against 97/125: 87.5% − 77.6% = 9.9 points.
        let list = try #require(compute(
            recent(7, tags: ["pricing"]) + recent(1) + earlier(97, tags: ["pricing"]) + earlier(28)
        ))

        #expect(list.isEmpty)
    }

    @Test func aRiseOfExactlyTenPointsIsListed() throws {
        // 3/10 against 2/10; in floating point 0.3 − 0.2 is just under 0.1.
        let list = try #require(compute(recent(3, tags: ["pricing"]) + recent(7) + earlier(2, tags: ["pricing"]) + earlier(8)))

        #expect(list.rising.map(\.id) == ["tag:pricing"])
    }

    @Test func aFallOfJustUnderTenPointsIsLeftOut() throws {
        // 97/125 against 7/8.
        let list = try #require(compute(
            recent(97, tags: ["pricing"]) + recent(28) + earlier(7, tags: ["pricing"]) + earlier(1)
        ))

        #expect(list.isEmpty)
    }

    @Test func aFallOfExactlyTenPointsIsListed() throws {
        let list = try #require(compute(recent(2, tags: ["pricing"]) + recent(8) + earlier(3, tags: ["pricing"]) + earlier(7)))

        #expect(list.fading.map(\.id) == ["tag:pricing"])
        #expect(list.rising.isEmpty)
    }

    // MARK: Limits and order

    @Test func atMostThreeRisingLargestMoveFirst() throws {
        // 10 meetings a window: birch 5/10, dogwood 4/10, cedar 3/10 and alder 3/10 against 1/10,
        // moves of 50, 40, 30 and 20 points.
        let all = ["alder", "birch", "cedar", "dogwood"]
        let list = try #require(compute(
            recent(3, tags: all) + recent(1, tags: ["birch", "dogwood"]) + recent(1, tags: ["birch"]) + recent(5)
                + earlier(1, tags: ["alder"]) + earlier(9)
        ))

        #expect(list.rising.map(\.id) == ["tag:birch", "tag:dogwood", "tag:cedar"])
        #expect(list.fading.isEmpty)
    }

    @Test func atMostThreeFadingLargestMoveFirst() throws {
        let all = ["alder", "birch", "cedar", "dogwood"]
        let list = try #require(compute(
            earlier(3, tags: all) + earlier(1, tags: ["birch", "dogwood"]) + earlier(1, tags: ["birch"]) + earlier(5)
                + recent(1, tags: ["alder"]) + recent(9)
        ))

        #expect(list.fading.map(\.id) == ["tag:birch", "tag:dogwood", "tag:cedar"])
        #expect(list.rising.isEmpty)
    }

    @Test func anEqualMoveFollowsTheGraphsRankOrder() throws {
        // alder 3/5 against 2/10 and birch 4/5 against 4/10 both rise 40 points; birch has more
        // meetings across both windows, so it ranks first despite its name.
        let list = try #require(compute(
            recent(3, tags: ["alder", "birch"]) + recent(1, tags: ["birch"]) + recent(1)
                + earlier(2, tags: ["alder", "birch"]) + earlier(2, tags: ["birch"]) + earlier(6)
        ))

        #expect(list.rising.map(\.id) == ["tag:birch", "tag:alder"])
    }

    // MARK: Kinds and names

    @Test func everyKindIsConsidered() throws {
        let orla = F.person("Orla Fenwick")
        let orlaRef = F.speaker("Orla", person: orla.id)
        let rising = (0..<3).map { F.facet(start: F.day(-$0), speakers: [orlaRef], project: "Harbour App", tags: ["pricing"]) }
        let list = try #require(compute(rising + recent(2) + earlier(5), people: [orla]))

        #expect(Set(list.rising.map(\.kind)) == [.person, .project, .tag])
        #expect(list.rising.first { $0.kind == .person }?.name == "Orla Fenwick")
        #expect(list.rising.first { $0.kind == .project }?.id == "project:harbour app")
    }

    @Test func aNameNodeShowsItsNewestSpelling() throws {
        let list = try #require(compute(
            [F.facet(start: F.day(-40), speakers: [F.speaker("pip ardent")])]
                + (0..<3).map { F.facet(start: F.day(-$0), speakers: [F.speaker($0 == 0 ? "Pip Ardent" : "pip ardent")]) }
                + recent(2) + earlier(9)
        ))

        #expect(list.rising.map(\.name) == ["Pip Ardent"])
    }

    // MARK: Windows

    @Test func facetsOutsideBothWindowsAreIgnored() {
        // The earlier window holds 4; meetings 60 days back and after today count nowhere.
        let outside = [
            F.facet(start: F.day(-60, hour: 23), tags: ["pricing"]),
            F.facet(start: F.day(-90), tags: ["pricing"]),
            F.facet(start: F.day(1, hour: 0), tags: ["pricing"]),
        ]

        #expect(compute(outside + recent(3, tags: ["pricing"]) + recent(2) + earlier(4)) == nil)
    }

    @Test func theWindowsMeetAtLocalMidnight() throws {
        // Each window holds exactly 5 with its first and last minute; tomorrow's midnight is out.
        let recentStart = F.day(-29, hour: 0)
        let list = try #require(compute(
            [F.facet(start: recentStart, tags: ["pricing"]), F.facet(start: F.day(1, hour: 0), tags: ["pricing"])]
                + recent(3, tags: ["pricing"]) + recent(1)
                + [F.facet(start: recentStart.addingTimeInterval(-60)), F.facet(start: F.day(-59, hour: 0))] + earlier(3)
        ))

        #expect(list.rising.map(\.share) == [4.0 / 5.0])
        #expect(list.rising.map(\.shareBefore) == [0])
    }
}
