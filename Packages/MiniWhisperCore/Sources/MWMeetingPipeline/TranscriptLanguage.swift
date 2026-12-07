import Foundation
import MWMeetings
import NaturalLanguage

/// The language a transcript is in, recognised on device. The summary request names it, so the
/// model need not settle the language at the first word of its reply (bug #3).
struct TranscriptLanguage: Equatable, Sendable {
    /// The BCP 47 code, such as `en`.
    let code: String

    /// Below this the text is too short or too mixed to name one language. English meetings score
    /// 0.87 and above; a one-line one 0.28.
    private static let transcriptConfidence = 0.7
    /// A title is in another language only this surely. The wrong titles of bug #3 score 0.98 and
    /// above; real English titles at most 0.5 for any other language.
    private static let subjectConfidence = 0.9

    /// The language of the meeting's speech, its segments' text without speaker headings.
    static func of(_ meeting: LoadedMeeting) -> TranscriptLanguage? {
        detect(meeting.segments.map(\.text).joined(separator: "\n"))
    }

    /// Nil when no language reaches `transcriptConfidence`.
    static func detect(_ text: String) -> TranscriptLanguage? {
        guard let (language, confidence) = likeliest(text), confidence >= transcriptConfidence else { return nil }
        return TranscriptLanguage(code: language.rawValue)
    }

    /// The name the prompt uses, in English: "English", "Italian".
    var name: String { Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code }

    /// Whether `subject` is surely written in a language other than this one.
    func isForeign(_ subject: String) -> Bool {
        guard let (language, confidence) = Self.likeliest(subject) else { return false }
        return language.rawValue != code && confidence >= Self.subjectConfidence
    }

    private static func likeliest(_ text: String) -> (NLLanguage, Double)? {
        // NLLanguageRecognizer is not Sendable, so each call makes its own.
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.languageHypotheses(withMaximum: 1).first.map { ($0.key, $0.value) }
    }
}
