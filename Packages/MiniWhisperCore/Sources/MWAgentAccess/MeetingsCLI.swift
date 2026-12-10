import Foundation
import MWGraph
import MWMeetings
import MWSupport
import MWVoices

/// `mini-whisper meetings …` (design §5.3, R21; v14 R30). It is handed only a `MeetingReading`
/// and the remembered people, so no write is reachable. Exit 0 on success; 2 on a usage error, a
/// bad or unknown id or focus, or a summary request for a meeting without one (planning decision 29).
public struct MeetingsCLI: Sendable {
    private static let usage = """
        usage: mini-whisper meetings list [--project <name>] [--tag <tag>] [--json]
               mini-whisper meetings transcript <id>
               mini-whisper meetings summary <id>
               mini-whisper meetings search <text> [--json]
               mini-whisper meetings graph [--range all|12m|90d] [--focus <name-or-id>]
        <id> is a meeting UUID or at least its first 8 hex characters.

        """
    private static let commands: Set = ["list", "transcript", "summary", "search", "graph"]

    /// One stderr line.
    private struct Failure: Error {
        let line: String
    }

    private let reader: any MeetingReading
    private let generator: String
    private let timeZone: TimeZone
    private let people: [Person]
    private let now: @Sendable () -> Date

    public init(
        reader: any MeetingReading, generator: String, timeZone: TimeZone = .current,
        people: [Person] = [], now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.reader = reader
        self.generator = generator
        self.timeZone = timeZone
        self.people = people
        self.now = now
    }

    /// `arguments` follow `meetings`. `out` and `err` receive text to write verbatim; every
    /// piece ends in a newline.
    public func run(_ arguments: [String], out: (String) -> Void, err: (String) -> Void) -> Int32 {
        guard let command = arguments.first, Self.commands.contains(command) else { return usageError(err) }
        // The command name only: ids and search text stay out of the log.
        Log.meeting.info("cli: \(command)")
        let rest = Array(arguments.dropFirst())
        let json = rest.last == "--json"
        let operands = Array(rest.dropLast(json ? 1 : 0))

        let result: Result<String, Failure>
        switch (command, operands.count) {
        case ("list", _):
            guard let values = Self.options(operands, ["--project", "--tag"]) else { return usageError(err) }
            result = list(json: json, project: values["--project"], tag: values["--tag"])
        case ("transcript", 1) where !json:
            result = meeting(operands[0]).map {
                MeetingMarkdown.transcript($0, generator: generator, timeZone: timeZone)
            }
        case ("summary", 1) where !json:
            result = meeting(operands[0]).flatMap { loaded in
                Result { try MeetingMarkdown.summary(loaded, generator: generator, timeZone: timeZone) }
                    .mapError { _ in Failure(line: "no summary for meeting \(operands[0])") }
            }
        case ("search", _):
            let query = operands.joined(separator: " ")
            guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return usageError(err) }
            result = search(query, json: json)
        case ("graph", _):
            // The output is always JSON, so a trailing `--json` changes nothing.
            guard let values = Self.options(operands, ["--range", "--focus"]),
                  let range = GraphRange(rawValue: values["--range"] ?? GraphRange.all.rawValue)
            else { return usageError(err) }
            result = graph(range: range, focus: values["--focus"])
        default:
            return usageError(err)
        }

        switch result {
        case .success(let text):
            out(text)
            return 0
        case .failure(let failure):
            err(failure.line + "\n")
            return 2
        }
    }

    private func usageError(_ err: (String) -> Void) -> Int32 {
        err(Self.usage)
        return 2
    }

    /// Each of `names` with its value, at most once, in any order; nil on anything else.
    private static func options(_ operands: [String], _ names: Set<String>) -> [String: String]? {
        var values: [String: String] = [:]
        var rest = operands[...]
        while let option = rest.popFirst() {
            guard names.contains(option), values[option] == nil,
                  let value = rest.popFirst(), !names.contains(value), value != "--json"
            else { return nil }
            values[option] = value
        }
        return values
    }

    private func list(json: Bool, project: String?, tag: String?) -> Result<String, Failure> {
        index().map { MeetingFilter.apply($0, project: project, tag: tag) }.flatMap { entries in
            guard !json else { return encoded(entries) }
            let day = formatter("yyyy-MM-dd")
            let time = formatter("HH:mm")
            let lines = entries.map { entry in
                [
                    Self.idText(entry.id), day.string(from: entry.startedAt), time.string(from: entry.startedAt),
                    MeetingTime.format(entry.duration), entry.title,
                ].joined(separator: "  ") + "\n"
            }
            return .success(lines.joined())
        }
    }

    private func search(_ query: String, json: Bool) -> Result<String, Failure> {
        index().flatMap { entries in
            // An unreadable meeting is skipped, as the store skips it when rebuilding the index.
            let hits = MeetingSearch().search(query, in: entries.compactMap { try? reader.load($0.id) })
            guard !json else { return encoded(hits) }
            let titles = Dictionary(entries.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
            let lines = hits.flatMap { hit in
                let id = Self.idText(hit.meetingID)
                var lines: [String] = []
                if hit.snippets.isEmpty, let title = titles[hit.meetingID],
                   title.range(of: needle, options: .caseInsensitive) != nil {
                    lines.append("\(id)  -  title  \(title)\n")
                }
                if let project = hit.project { lines.append("\(id)  -  project  \(project)\n") }
                lines += (hit.tags ?? []).map { "\(id)  -  tag  \($0)\n" }
                return lines + hit.snippets.map { snippet in
                    let time = snippet.time.map(MeetingTime.format) ?? "-"
                    return "\(id)  \(time)  \(snippet.source.rawValue)  \(snippet.text)\n"
                }
            }
            return .success(lines.joined())
        }
    }

    private func graph(range: GraphRange, focus: String?) -> Result<String, Failure> {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        return GraphQuery.run(reader: reader, people: people, range: range, focus: focus, now: now(), calendar: calendar)
            .mapError { Failure(line: $0.localizedDescription) }
            .flatMap { encoded($0) }
    }

    private func meeting(_ text: String) -> Result<LoadedMeeting, Failure> {
        MeetingID.resolve(text, in: reader)
            .mapError { Failure(line: $0.localizedDescription) }
            .flatMap { id in
                Result { try reader.load(id) }
                    .mapError { Failure(line: "could not read meeting \(text): \($0.localizedDescription)") }
            }
    }

    private func index() -> Result<[IndexEntry], Failure> {
        Result { try reader.index() }
            .mapError { Failure(line: MeetingIDError.unreadable($0.localizedDescription).localizedDescription) }
    }

    private func encoded(_ value: some Encodable) -> Result<String, Failure> {
        Result { String(decoding: try MeetingCoding.encoder().encode(value), as: UTF8.self) + "\n" }
            .mapError { Failure(line: "could not encode JSON: \($0.localizedDescription)") }
    }

    private func formatter(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter
    }

    private static func idText(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }
}
