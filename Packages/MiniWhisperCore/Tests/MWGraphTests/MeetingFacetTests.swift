import Foundation
import Testing

import MWGraph
import MWMeetings
import MWTestSupport

@Suite struct MeetingFacetTests {
    private typealias F = GraphFixtures

    @Test func aFacetCarriesWhatTheGraphNeedsOfAMeeting() throws {
        let orla = UUID()
        let stored = F.stored(
            title: "Harbour planning", start: F.day(-3), duration: 2400,
            speakers: [F.speaker("Wren", id: 0, isUser: true), F.speaker("Orla Fenwick", id: 1, person: orla)],
            project: "Harbour app", tags: ["roadmap", "pricing"]
        )

        let facet = try #require(MeetingFacet(meeting: stored.meeting))

        #expect(facet.id == stored.meeting.id)
        #expect(facet.start == F.day(-3))
        #expect(facet.duration == 2400)
        #expect(facet.title == "Harbour planning")
        #expect(facet.speakers == [
            SpeakerRef(id: 0, name: "Wren", isUser: true, person: nil),
            SpeakerRef(id: 1, name: "Orla Fenwick", isUser: false, person: orla),
        ])
        #expect(facet.project == "Harbour app")
        #expect(facet.tags == ["roadmap", "pricing"])
    }

    @Test func anUnfiledMeetingHasNoProjectAndNoTags() throws {
        let facet = try #require(MeetingFacet(meeting: F.stored().meeting))

        #expect(facet.project == nil)
        #expect(facet.tags.isEmpty)
    }

    @Test func aTestCallHasNoFacet() {
        #expect(MeetingFacet(meeting: F.stored(testCall: true).meeting) == nil)
    }

    @Test func aMeetingWithoutAnEndHasNoFacet() {
        #expect(MeetingFacet(meeting: F.stored(ended: false).meeting) == nil)
    }

    @Test func awaitsFilingIsCopiedFromTheMeeting() throws {
        let plan = "## Summary\n\nA plan."
        let waiting = try #require(MeetingFacet(meeting: F.stored(summary: plan).meeting))
        let filed = try #require(MeetingFacet(meeting: F.stored(summary: plan, tags: ["roadmap"]).meeting))
        let asked = try #require(MeetingFacet(meeting: F.stored(summary: plan, asked: true).meeting))

        #expect(waiting.awaitsFiling)
        #expect(!filed.awaitsFiling)
        #expect(!asked.awaitsFiling)
    }

    @Test func countedDropsFacetsUnderSixtySeconds() {
        let short = F.facet(duration: 59.9)
        let minute = F.facet(duration: 60)

        let counted = MeetingFacet.counted([short, minute], in: .all, now: F.now, calendar: F.calendar)

        #expect(counted.map(\.id) == [minute.id])
    }

    @Test func countedKeepsFacetsStartedAtOrAfterTheRangesStart() throws {
        let start = try #require(GraphRange.last90Days.start(now: F.now, calendar: F.calendar))
        let before = F.facet(start: start.addingTimeInterval(-1))
        let atStart = F.facet(start: start)
        let today = F.facet(start: F.now)

        let counted = MeetingFacet.counted(
            [before, atStart, today], in: .last90Days, now: F.now, calendar: F.calendar
        )

        #expect(counted.map(\.id) == [atStart.id, today.id])
    }

    @Test func allTimeKeepsEveryStart() {
        let old = F.facet(start: F.day(-4000))

        #expect(MeetingFacet.counted([old], in: .all, now: F.now, calendar: F.calendar).map(\.id) == [old.id])
    }
}
