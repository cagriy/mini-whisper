import Foundation
import MWGraph
import MWMeetings
import MWVoices

/// Builders for the graph's tests: facets, speakers, people and stored meetings, all on one
/// fixed clock. Names are invented.
public enum GraphFixtures {
    /// 2027-09-18T10:00:00Z, a Saturday.
    public static let now = Date(timeIntervalSince1970: 1_821_261_600)

    /// Gregorian in UTC, so local days are UTC days.
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// `now` moved by whole days, negative into the past.
    public static func day(_ offset: Int, hour: Int = 10) -> Date {
        let midnight = calendar.startOfDay(for: now)
        let date = calendar.date(byAdding: .day, value: offset, to: midnight)!
        return date.addingTimeInterval(Double(hour) * 3600)
    }

    public static func facet(
        id: UUID = UUID(),
        start: Date = day(-1),
        duration: Double = 1800,
        title: String = "Weekly sync",
        speakers: [SpeakerRef] = [],
        project: String? = nil,
        tags: [String] = [],
        awaitsFiling: Bool = false
    ) -> MeetingFacet {
        MeetingFacet(
            id: id, start: start, duration: duration, title: title, speakers: speakers,
            project: project, tags: tags, awaitsFiling: awaitsFiling
        )
    }

    /// A named speaker who is not the user, unless `isUser` says so.
    public static func speaker(_ name: String, id: Int = 1, isUser: Bool = false, person: UUID? = nil) -> SpeakerRef {
        SpeakerRef(id: id, name: name, isUser: isUser, person: person)
    }

    /// A remembered person, as `voices.json` holds one.
    public static func person(_ name: String, id: UUID = UUID(), aliases: [UUID] = [], isUser: Bool = false) -> Person {
        Person(id: id, name: name, isUser: isUser, createdAt: day(-400), aliases: aliases)
    }

    /// A kept meeting as the store returns it. `speakers` become its speaker labels in order;
    /// `ended: false` leaves it unfinished; `summary` is the summary's text; `testCall` tags it
    /// as a test call.
    public static func stored(
        id: UUID = UUID(),
        title: String = "Weekly sync",
        start: Date = day(-1),
        duration: Double = 1800,
        ended: Bool = true,
        speakers: [SpeakerRef] = [],
        summary: String? = nil,
        project: String? = nil,
        tags: [String] = [],
        asked: Bool = false,
        testCall: Bool = false
    ) -> LoadedMeeting {
        var meeting = Meeting(
            id: id,
            title: title,
            startedAt: start,
            endedAt: ended ? start.addingTimeInterval(duration) : nil,
            durationSeconds: duration,
            mode: .remote,
            app: "Zoom",
            engine: .speechmaticsStandard,
            userName: "Wren",
            speakers: speakers.map { SpeakerLabel(id: $0.id, name: $0.name, isUser: $0.isUser, person: $0.person) },
            summary: summary.map {
                Summary(
                    text: $0, model: "claude-sonnet-5-5", createdAt: start.addingTimeInterval(duration + 30),
                    inputTokens: 4000, outputTokens: 300, costUSD: 0.011
                )
            },
            test: testCall ? TestCallTag(scenarioID: "graph-fixture", revision: 1, scenarioTitle: "Fixture call") : nil
        )
        meeting.updateFiling(MeetingFiling(project: project, tags: tags, asked: asked))
        return LoadedMeeting(meeting: meeting)
    }
}
