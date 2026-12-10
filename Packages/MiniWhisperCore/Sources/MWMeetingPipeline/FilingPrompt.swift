import Foundation
import MWConfig
import MWMeetings

/// What a summary request asks about filing: the projects the reply may name and the tags in
/// use (design §5 Interfaces, Summary request).
public struct FilingRequest: Sendable, Equatable {
    /// Nil when the project was fixed by hand: no list and no project rule are sent.
    public var projects: [MeetingProject]?
    /// The tags in use, most used first.
    public var vocabulary: [String]

    public init(projects: [MeetingProject]?, vocabulary: [String]) {
        self.projects = projects
        self.vocabulary = vocabulary
    }
}

/// The code-owned filing rule and the data blocks it refers to. Names, hints and tags enter
/// the request only escaped, inside blocks the data rule names (R19).
enum FilingPrompt {
    private static let tagsLine = "tags: <up to five tags, separated by commas>"
    private static let tagRule = """
        Tags name the meeting's topics, not its people or its date. Write them in lowercase English, one \
        to three words each, whatever the transcript's language. Reuse a tag from the list between <tags> \
        and </tags> wherever one fits; write a new one only when none does.
        """

    /// The summary request's rule: the block follows the title line, whatever the prompt file asks.
    static func rule(_ request: FilingRequest) -> String {
        (["After the title line write this block, as plain lines and not in a code block, then the write-up:"]
            + filingBlock(request)
            + [tagRule + " Write the block even where the instructions above ask for another format."])
            .joined(separator: "\n")
    }

    /// A filing-only request's rule: the block is the whole reply (design §5 Interfaces, Tag older
    /// meetings request).
    static func standaloneRule(_ request: FilingRequest) -> String {
        (["Reply with this block only, as plain lines and not in a code block:"] + filingBlock(request) + [tagRule])
            .joined(separator: "\n")
    }

    private static func filingBlock(_ request: FilingRequest) -> [String] {
        var lines = ["<filing>"]
        if let projects = request.projects {
            if projects.isEmpty {
                lines += [
                    tagsLine,
                    "new project: <only when the meeting belongs to a continuing piece of work: a short name "
                        + "for it; otherwise none>",
                ]
            } else {
                lines += [
                    "project: <one name from the list between <projects> and </projects>, copied exactly, or none>",
                    tagsLine,
                    "new project: <only when no listed project fits and the meeting belongs to a continuing "
                        + "piece of work: a short name for it; otherwise none>",
                ]
            }
        } else {
            lines.append(tagsLine)
        }
        return lines + ["</filing>"]
    }

    /// The user message's `<projects>` and `<tags>` blocks; an empty one is left out.
    static func blocks(_ request: FilingRequest) -> [String] {
        var blocks: [String] = []
        if let projects = request.projects, !projects.isEmpty {
            let lines = projects.map { project in
                "- " + (project.hint.isEmpty ? project.name : project.name + ": " + project.hint)
            }
            blocks.append(block("projects", lines.joined(separator: "\n")))
        }
        if !request.vocabulary.isEmpty {
            blocks.append(block("tags", request.vocabulary.joined(separator: ", ")))
        }
        return blocks
    }

    /// The data rule's words for the blocks `blocks(_:)` sends; nil when it sends none.
    static func dataClause(_ request: FilingRequest) -> String? {
        var parts: [String] = []
        if request.projects?.isEmpty == false { parts.append("the user's projects between <projects> and </projects>") }
        if !request.vocabulary.isEmpty { parts.append("the tags in use between <tags> and </tags>") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// `body` escaped between `<tag>` and `</tag>`.
    static func block(_ tag: String, _ body: String) -> String {
        ["<\(tag)>", MeetingTextEscaping.escaped(body, closing: tag), "</\(tag)>"].joined(separator: "\n")
    }
}
