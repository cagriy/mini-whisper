import Foundation
import MWMeetings

/// The list filters the CLI and the MCP server share (design §5 Interfaces): the project ignoring
/// case, the tag after lowercasing, both when given.
enum MeetingFilter {
    static func apply(_ entries: [IndexEntry], project: String?, tag: String?) -> [IndexEntry] {
        let tag = tag?.lowercased()
        return entries.filter { entry in
            if let project, entry.project?.compare(project, options: .caseInsensitive) != .orderedSame {
                return false
            }
            if let tag, !(entry.tags ?? []).contains(tag) { return false }
            return true
        }
    }
}
