import Foundation
import MWMeetings

/// A meetings library held in memory, read-only, for the graph and the agent's tests. Its index
/// rows carry each meeting's end time and duration, newest first as the store writes them. An id
/// in `unreadable` stays in the index while its files cannot be read; `indexFails` makes the
/// index itself unreadable. Build the meetings with `GraphFixtures.stored`.
public struct GraphLibrary: MeetingReading {
    public let meetings: [LoadedMeeting]
    public let unreadable: Set<UUID>
    public let indexFails: Bool

    public init(_ meetings: [LoadedMeeting], unreadable: Set<UUID> = [], indexFails: Bool = false) {
        self.meetings = meetings
        self.unreadable = unreadable
        self.indexFails = indexFails
    }

    public func index() throws -> [IndexEntry] {
        guard !indexFails else { throw CocoaError(.fileReadCorruptFile) }
        return meetings.map(\.meeting).sorted { $0.startedAt > $1.startedAt }.map { meeting in
            IndexEntry(
                id: meeting.id, title: meeting.title, startedAt: meeting.startedAt, endedAt: meeting.endedAt,
                duration: meeting.durationSeconds, mode: meeting.mode, app: meeting.app, engine: meeting.engine,
                speakerCount: meeting.speakers.count, costUSD: meeting.totalCostUSD,
                hasSummary: meeting.summary != nil, audioBytes: 0,
                excerpt: meeting.summary.map { SummaryDocument.excerpt(ofSummary: $0.text) } ?? "",
                test: meeting.test, project: meeting.filing?.project,
                tags: meeting.filing.flatMap { $0.tags.isEmpty ? nil : $0.tags }
            )
        }
    }

    public func load(_ id: UUID) throws -> LoadedMeeting {
        guard !unreadable.contains(id) else { throw CocoaError(.fileReadCorruptFile) }
        guard let loaded = meetings.first(where: { $0.meeting.id == id }) else { throw CocoaError(.fileReadNoSuchFile) }
        return loaded
    }
}
