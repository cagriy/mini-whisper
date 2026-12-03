import Foundation

/// The rules for a project's name (design §5): one line, at most 60 characters, compared
/// ignoring case wherever a name is looked up.
public enum ProjectName {
    public static let maximumLength = 60

    /// Control characters and newlines become spaces, runs of whitespace collapse, the
    /// ends are trimmed and the result is cut to 60 characters; nil when nothing is left.
    public static func sanitised(_ raw: String) -> String? {
        let name = singleLine(raw, limit: maximumLength)
        return name.isEmpty ? nil : name
    }

    public static func same(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: .caseInsensitive) == .orderedSame
    }

    static func singleLine(_ raw: String, limit: Int) -> String {
        let spaced = String(
            String.UnicodeScalarView(
                raw.unicodeScalars.map {
                    CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : $0
                }
            )
        )
        let collapsed = spaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(collapsed.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }
}
