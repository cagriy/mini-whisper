import Foundation
import MWTestSupport

import MWMeetings

/// A reader over meetings held in memory, in the given order; it has no write API to reach.
struct InMemoryReader: MeetingReading {
    let meetings: [LoadedMeeting]

    func index() throws -> [IndexEntry] {
        meetings.map {
            IndexEntry(
                id: $0.meeting.id, title: $0.meeting.title, startedAt: $0.meeting.startedAt, endedAt: nil,
                duration: 0, mode: .remote, app: nil, engine: .speechmaticsStandard, speakerCount: 1,
                costUSD: 0, hasSummary: false, audioBytes: 0, excerpt: "",
                project: $0.meeting.filing?.project, tags: $0.meeting.filing.flatMap { $0.tags.isEmpty ? nil : $0.tags }
            )
        }
    }

    func load(_ id: UUID) throws -> LoadedMeeting {
        guard let loaded = meetings.first(where: { $0.meeting.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        return loaded
    }
}

/// Four meetings, newest first: two under Alpha, one under Beta whose transcript mentions the
/// budget, and one unfiled.
enum FiledMeetings {
    static let kickoffID = UUID(uuidString: "a1000000-0000-4000-8000-000000000001")!
    static let reviewID = UUID(uuidString: "a2000000-0000-4000-8000-000000000002")!
    static let betaID = UUID(uuidString: "b3000000-0000-4000-8000-000000000003")!
    static let unfiledID = UUID(uuidString: "c4000000-0000-4000-8000-000000000004")!

    static func reader() -> InMemoryReader {
        let base = Date(timeIntervalSince1970: 1_794_222_000)  // 2026-11-09T11:00:00Z
        func meeting(
            _ id: UUID, _ title: String, _ minutes: Double, project: String?, tags: [String],
            segments: [Segment] = []
        ) -> LoadedMeeting {
            var loaded = MeetingFixtures.make(
                id: id, title: title, startedAt: base.addingTimeInterval(minutes * 60), segments: segments
            )
            loaded.meeting.updateFiling(MeetingFiling(project: project, tags: tags))
            return loaded
        }
        return InMemoryReader(meetings: [
            meeting(kickoffID, "Alpha kickoff", 30, project: "Alpha", tags: ["budget", "hiring"]),
            meeting(reviewID, "Alpha review", 20, project: "Alpha", tags: ["roadmap"]),
            meeting(betaID, "Beta sync", 10, project: "Beta", tags: ["budget"], segments: [
                Segment(speaker: 0, start: 5, end: 9, text: "We reviewed the budget.", session: 1),
            ]),
            meeting(unfiledID, "Weekly sync", 0, project: nil, tags: []),
        ])
    }
}
