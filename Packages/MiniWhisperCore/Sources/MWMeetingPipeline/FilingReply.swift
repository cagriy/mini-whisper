import Foundation
import MWConfig
import MWMeetings

/// The `<filing>` block of a summary reply, as written. The reply is untrusted: `resolved`
/// turns it into what may be stored (design §5 Interfaces, §5 Security).
public struct FilingReply: Sendable, Equatable {
    public var project: String?
    /// The comma-separated items, trimmed, empty ones dropped.
    public var tags: [String]
    public var newProject: String?

    public init(project: String?, tags: [String], newProject: String?) {
        self.project = project
        self.tags = tags
        self.newProject = newProject
    }

    private enum Key: String, CaseIterable {
        case project, tags, newProject = "new project"
    }

    /// Takes the first `<filing>` block out of `reply`, with the blank lines it leaves, and reads
    /// it. A block with no closing tag ends before its first line that is not a key.
    public static func peel(_ reply: String) -> (text: String, filing: FilingReply?) {
        guard let open = reply.range(of: "<filing>", options: .caseInsensitive) else { return (reply, nil) }
        let body: Substring
        let end: String.Index
        // A closing tag past another opening one belongs to that block, not this one.
        let next = reply.range(of: "<filing>", options: .caseInsensitive, range: open.upperBound..<reply.endIndex)
        let rest = open.upperBound..<(next?.lowerBound ?? reply.endIndex)
        if let close = reply.range(of: "</filing>", options: .caseInsensitive, range: rest) {
            body = reply[open.upperBound..<close.lowerBound]
            end = close.upperBound
        } else {
            end = unterminatedEnd(reply, from: open.upperBound)
            body = reply[open.upperBound..<end]
        }
        var values: [Key: String] = [:]
        for line in body.split(whereSeparator: \.isNewline) {
            guard let (key, value) = keyed(line), values[key] == nil else { continue }
            values[key] = value
        }
        let filing = FilingReply(
            project: values[.project],
            tags: (values[.tags] ?? "").split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
            newProject: values[.newProject]
        )
        return (joined(reply[..<open.lowerBound], reply[end...]), filing)
    }

    /// What may be stored: a project only when listed in the request and configured now (in the
    /// configured spelling), tags through `TagText`, and a suggestion only when no project was
    /// found, the request carried a list and the meeting has not declined it.
    public func resolved(
        for request: FilingRequest, current: [MeetingProject], declined: [String]
    ) -> (project: String?, tags: [String], suggestion: String?) {
        var tags: [String] = []
        for item in self.tags {
            guard tags.count < MeetingFiling.maximumModelTags else { break }
            if let tag = TagText.sanitised(item), !tags.contains(tag) { tags.append(tag) }
        }
        guard let listed = request.projects else { return (nil, tags, nil) }

        func configured(_ name: String) -> String? {
            current.first { ProjectName.same($0.name, name) }?.name
        }
        // A listed name wins over the word "none".
        if let value = project.flatMap(ProjectName.sanitised),
           listed.contains(where: { ProjectName.same($0.name, value) }),
           let name = configured(value) {
            return (name, tags, nil)
        }
        guard let suggestion = newProject.flatMap(ProjectName.sanitised), !ProjectName.same(suggestion, "none")
        else { return (nil, tags, nil) }
        if let name = configured(suggestion) { return (name, tags, nil) }
        if declined.contains(where: { ProjectName.same($0, suggestion) }) { return (nil, tags, nil) }
        return (nil, tags, suggestion)
    }

    /// The key and trimmed value of a `key: value` line; nil for any other line.
    private static func keyed(_ line: Substring) -> (Key, String)? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let name = line[..<colon].split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        guard let key = Key(rawValue: name) else { return nil }
        return (key, line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }

    /// The end of the last key line after an unclosed `<filing>`.
    private static func unterminatedEnd(_ reply: String, from start: String.Index) -> String.Index {
        var end = start
        var lineStart = start
        // The rest of the opening tag's line, when blank, belongs to the block.
        if let newline = reply[start...].firstIndex(where: \.isNewline),
           reply[start..<newline].allSatisfy(\.isWhitespace) {
            lineStart = reply.index(after: newline)
        }
        while lineStart < reply.endIndex {
            let lineEnd = reply[lineStart...].firstIndex(where: \.isNewline) ?? reply.endIndex
            guard keyed(reply[lineStart..<lineEnd]) != nil else { break }
            end = lineEnd
            lineStart = lineEnd < reply.endIndex ? reply.index(after: lineEnd) : lineEnd
        }
        return end
    }

    /// The text around the block, rejoined by the larger of the two line breaks either side,
    /// at most one blank line.
    private static func joined(_ before: Substring, _ after: Substring) -> String {
        let trailing = before.reversed().prefix(while: \.isWhitespace)
        let leading = after.prefix(while: \.isWhitespace)
        let head = before.dropLast(trailing.count)
        let tail = after.dropFirst(leading.count)
        if head.isEmpty { return String(tail) }
        if tail.isEmpty { return String(head) }
        let breaks = max(trailing.filter(\.isNewline).count, leading.filter(\.isNewline).count)
        let separator = breaks == 0 ? " " : String(repeating: "\n", count: min(breaks, 2))
        return head + separator + tail
    }
}
