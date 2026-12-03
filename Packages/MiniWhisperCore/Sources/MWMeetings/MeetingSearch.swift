import Foundation

/// One labelled excerpt around a match.
public struct SearchSnippet: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        case transcript, note, summary
    }

    public var source: Source
    /// Meeting seconds; `nil` for the summary.
    public var time: Double?
    public var text: String

    public init(source: Source, time: Double?, text: String) {
        self.source = source
        self.time = time
        self.text = text
    }
}

/// A matching meeting; a match in the title, project or tags alone carries no snippets.
public struct SearchHit: Codable, Sendable, Equatable {
    public var meetingID: UUID
    public var snippets: [SearchSnippet]
    /// The meeting's project when it contains the query.
    public var project: String?
    /// The meeting's tags that contain the query; nil when none does.
    public var tags: [String]?

    public init(meetingID: UUID, snippets: [SearchSnippet], project: String? = nil, tags: [String]? = nil) {
        self.meetingID = meetingID
        self.snippets = snippets
        self.project = project
        self.tags = tags
    }
}

/// Case-insensitive substring search over titles, projects, tags, transcripts, notes and summaries.
public struct MeetingSearch: Sendable {
    private static let snippetsPerMeeting = 2
    /// Characters of context kept on each side of a match.
    private static let context = 40

    public init() {}

    /// Hits in the order of `meetings`; snippets transcript, then notes, then summary, each by time.
    public func search(_ query: String, in meetings: [LoadedMeeting]) -> [SearchHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        func matches(_ text: String) -> Bool { text.range(of: needle, options: .caseInsensitive) != nil }
        return meetings.compactMap { loaded in
            let snippets = snippets(for: needle, in: loaded)
            let project = loaded.meeting.filing?.project.flatMap { matches($0) ? $0 : nil }
            let tags = loaded.meeting.filing?.tags.filter(matches) ?? []
            guard !snippets.isEmpty || matches(loaded.meeting.title) || project != nil || !tags.isEmpty
            else { return nil }
            return SearchHit(
                meetingID: loaded.meeting.id, snippets: snippets, project: project, tags: tags.isEmpty ? nil : tags
            )
        }
    }

    private func snippets(for needle: String, in loaded: LoadedMeeting) -> [SearchSnippet] {
        var found: [SearchSnippet] = []
        func scan(_ source: SearchSnippet.Source, _ entries: [(time: Double?, text: String)]) {
            for entry in entries where found.count < Self.snippetsPerMeeting {
                if let text = SearchExcerpt.around(needle, in: entry.text, context: Self.context) {
                    found.append(SearchSnippet(source: source, time: entry.time, text: text))
                }
            }
        }
        scan(.transcript, loaded.segments.sorted { $0.start < $1.start }.map { ($0.start, $0.text) })
        scan(.note, loaded.notes.sorted { $0.time < $1.time }.map { ($0.time, $0.text) })
        let summary = loaded.meeting.summary?.text.components(separatedBy: .newlines) ?? []
        scan(.summary, summary.filter { !$0.hasPrefix("#") }.map { (nil, Self.plain($0)) })
        return found
    }

    /// A summary line without its list marker and bold markers.
    private static func plain(_ line: String) -> String {
        var text = line.replacingOccurrences(of: "**", with: "")
        if text.hasPrefix("- ") { text.removeFirst(2) }
        return text
    }
}
