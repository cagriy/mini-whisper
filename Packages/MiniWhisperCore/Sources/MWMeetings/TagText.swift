import Foundation

/// The rules for a tag (design §5): lowercase, one to three words, at most 30 characters, in a
/// restricted alphabet that leaves no room for an instruction when tags are sent back to the model.
public enum TagText {
    public static let maximumLength = 30
    public static let maximumWords = 3

    private static let marks: Set<Character> = ["-", "+", "#", ".", "/", "&"]

    /// Lowercased, one leading `#` dropped, only letters, digits, spaces and `- + # . / &` kept,
    /// whitespace collapsed; nil when empty, over 30 characters or over three words.
    public static func sanitised(_ raw: String) -> String? {
        var text = Substring(raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
        if text.first == "#" { text = text.dropFirst() }
        let kept = text.map { character -> Character? in
            if character.isWhitespace { return " " }
            if character.isLetter || character.isNumber || marks.contains(character) { return character }
            return nil
        }
        let words = String(kept.compactMap { $0 }).split(separator: " ")
        let tag = words.joined(separator: " ")
        guard !tag.isEmpty, tag.count <= maximumLength, words.count <= maximumWords else { return nil }
        return tag
    }
}
