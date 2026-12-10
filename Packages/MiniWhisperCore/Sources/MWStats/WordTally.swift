import Foundation
import MWMeetings
import NaturalLanguage

/// One meeting's line in `word-counts.json`.
public struct WordEntry: Codable, Sendable, Equatable {
    public var computed: Date
    /// BCP 47 code of the transcript's dominant language, `und` when none was recognised.
    public var language: String
    /// False when the words are every word of three or more letters, not nouns.
    public var nouns: Bool
    public var words: [String: Int]
    /// Terms of the summary's topic headings, sorted.
    public var topics: [String]

    public init(computed: Date, language: String, nouns: Bool, words: [String: Int], topics: [String]) {
        self.computed = computed
        self.language = language
        self.nouns = nouns
        self.words = words
        self.topics = topics
    }

    private enum CodingKeys: String, CodingKey { case computed, language, nouns, words, topics }

    // `computed` is written as an ISO 8601 string whatever the encoder's date strategy. Fractional
    // seconds keep it comparable with a meeting's modification date after a round trip.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stamp = try container.decode(String.self, forKey: .computed)
        guard let computed = (try? Date(stamp, strategy: Self.stampStyle)) ?? (try? Date(stamp, strategy: .iso8601)) else {
            throw DecodingError.dataCorruptedError(forKey: .computed, in: container, debugDescription: "Not an ISO 8601 date")
        }
        self.computed = computed
        language = try container.decode(String.self, forKey: .language)
        nouns = try container.decode(Bool.self, forKey: .nouns)
        words = try container.decode([String: Int].self, forKey: .words)
        topics = try container.decode([String].self, forKey: .topics)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(computed.formatted(Self.stampStyle), forKey: .computed)
        try container.encode(language, forKey: .language)
        try container.encode(nouns, forKey: .nouns)
        try container.encode(words, forKey: .words)
        try container.encode(topics, forKey: .topics)
    }

    private static let stampStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}

/// A meeting's word counts and topic words, counted on device.
public enum WordTally {
    /// Whether the noun path can tag a language, by BCP 47 code.
    public typealias NounSupport = @Sendable (String) -> Bool

    public static let nounLimit = 200
    public static let fallbackLimit = 600

    public static let nounSupport: NounSupport = {
        NLTagger.availableTagSchemes(for: .word, language: NLLanguage($0)).contains(.lexicalClass)
    }

    public static func entry(for meeting: LoadedMeeting, computed: Date, nounSupport: NounSupport = nounSupport) -> WordEntry {
        entry(
            transcript: meeting.segments.map(\.text).joined(separator: "\n"),
            summary: meeting.meeting.summary?.text,
            computed: computed,
            nounSupport: nounSupport
        )
    }

    public static func entry(transcript: String, summary: String?, computed: Date, nounSupport: NounSupport = nounSupport) -> WordEntry {
        // NLLanguageRecognizer is not Sendable, so each call makes its own.
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(transcript)
        let language = recognizer.dominantLanguage
        let nouns = language.map { nounSupport($0.rawValue) } ?? false
        let terms: (String) -> [String] = { text in
            if nouns, let language { return Self.nouns(in: text, language: language) }
            return Self.plainWords(in: text)
        }

        var topics: Set<String> = []
        if let summary {
            let document = SummaryDocument(markdown: summary)
            if !document.isFourSection { topics = Set(document.topics.flatMap(terms)) }
        }
        return WordEntry(
            computed: computed,
            language: (language ?? .undetermined).rawValue,
            nouns: nouns,
            words: top(terms(transcript), limit: nouns ? nounLimit : fallbackLimit),
            topics: topics.sorted()
        )
    }

    /// The `limit` most frequent terms with their counts, ties broken alphabetically.
    private static func top(_ terms: [String], limit: Int) -> [String: Int] {
        let counts = terms.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        let kept = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }

    /// Nouns that are not personal names, as lower-cased lemmas where the tagger has one.
    private static func nouns(in text: String, language: NLLanguage) -> [String] {
        guard !text.isEmpty else { return [] }
        // NLTagger is not Sendable, so each call makes its own.
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .nameType, .lemma])
        tagger.string = text
        let whole = text.startIndex..<text.endIndex
        tagger.setLanguage(language, range: whole)
        var terms: [String] = []
        tagger.enumerateTags(in: whole, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation, .omitOther]) { tag, range in
            guard tag == .noun, tagger.tag(at: range.lowerBound, unit: .word, scheme: .nameType).0 != .personalName else { return true }
            let lemma = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue
            let term = (lemma.flatMap { $0.isEmpty ? nil : $0 } ?? String(text[range])).lowercased()
            if term.contains(where: \.isLetter) { terms.append(term) }
            return true
        }
        return terms
    }

    /// Every word of three or more letters, lower-cased; a number has none.
    private static func plainWords(in text: String) -> [String] {
        var terms: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, _, _, _ in
            guard let word, word.count(where: \.isLetter) >= 3 else { return }
            terms.append(word.lowercased())
        }
        return terms
    }
}
