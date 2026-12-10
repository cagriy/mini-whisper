import Foundation
import MWMeetings

/// What the graph needs of one speaker: free of identity, so one facet serves any `PersonIndex`.
public struct SpeakerRef: Sendable, Equatable {
    public let id: Int
    public let name: String
    public let isUser: Bool
    public let person: UUID?

    public init(id: Int, name: String, isUser: Bool, person: UUID?) {
        self.id = id
        self.name = name
        self.isUser = isUser
        self.person = person
    }

    public init(_ label: SpeakerLabel) {
        self.init(id: label.id, name: label.name, isUser: label.isUser, person: label.person)
    }
}

/// What the graph needs of one kept meeting (design §5 Data model › Facet).
public struct MeetingFacet: Sendable, Equatable {
    /// R4: shorter meetings are not counted.
    public static let minimumSeconds: Double = 60

    public let id: UUID
    public let start: Date
    /// Seconds recorded, paused spans excluded.
    public let duration: Double
    public let title: String
    public let speakers: [SpeakerRef]
    public let project: String?
    public let tags: [String]
    /// `Meeting.awaitsFiling`: a candidate for Tag older meetings.
    public let awaitsFiling: Bool

    public init(
        id: UUID, start: Date, duration: Double, title: String, speakers: [SpeakerRef],
        project: String?, tags: [String], awaitsFiling: Bool
    ) {
        self.id = id
        self.start = start
        self.duration = duration
        self.title = title
        self.speakers = speakers
        self.project = project
        self.tags = tags
        self.awaitsFiling = awaitsFiling
    }

    /// Nil for a test call and for a meeting that has not ended.
    public init?(meeting: Meeting) {
        guard meeting.test == nil, meeting.endedAt != nil else { return nil }
        self.init(
            id: meeting.id, start: meeting.startedAt, duration: meeting.durationSeconds, title: meeting.title,
            speakers: meeting.speakers.map(SpeakerRef.init), project: meeting.filing?.project,
            tags: meeting.filing?.tags ?? [], awaitsFiling: meeting.awaitsFiling
        )
    }

    /// R4's counting filter, shared by the page and the agent: 60 s or more, started in `range`.
    public static func counted(
        _ facets: [MeetingFacet], in range: GraphRange, now: Date, calendar: Calendar
    ) -> [MeetingFacet] {
        let start = range.start(now: now, calendar: calendar)
        return facets.filter { facet in
            facet.duration >= minimumSeconds && start.map { facet.start >= $0 } ?? true
        }
    }
}
