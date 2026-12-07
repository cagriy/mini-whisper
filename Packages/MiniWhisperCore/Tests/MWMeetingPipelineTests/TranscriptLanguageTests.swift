import Testing

@testable import MWMeetingPipeline
import MWMeetings
import MWTestSupport

@Suite struct TranscriptLanguageTests {
    static let italian = """
        Grazie a tutti per essere qui. Cominciamo con il lancio di Northwind.
        Il lancio slitta di una settimana se lo script di migrazione non viene approvato entro giovedì.
        """

    @Test func anEnglishMeetingIsEnglish() throws {
        let language = try #require(TranscriptLanguage.of(MeetingFixtures.northwind()))
        #expect(language == TranscriptLanguage(code: "en"))
        #expect(language.name == "English")
    }

    @Test func anItalianTranscriptIsItalian() throws {
        let language = try #require(TranscriptLanguage.detect(Self.italian))
        #expect(language.code == "it")
        #expect(language.name == "Italian")
    }

    @Test(arguments: ["", "Okay."])
    func tooLittleTextHasNoLanguage(_ text: String) {
        #expect(TranscriptLanguage.detect(text) == nil)
    }

    /// The titles bug #3 saw on English meetings, with the recogniser's confidence.
    @Test(arguments: [
        "Plataforma de IA: ruta a producción",  // es 0.98
        "Plateforme ACE, base de connaissances",  // fr 1.00
        "Piattaforma IA: decisione in sospeso",  // it 1.00
    ])
    func aTitleInAnotherLanguageIsForeign(_ subject: String) {
        #expect(TranscriptLanguage(code: "en").isForeign(subject))
    }

    /// Real English titles the recogniser is least sure of.
    @Test(arguments: [
        "AI Platform Demo",  // en 0.26
        "Microsoft Word",  // nl 0.50
        "Platform team restructure",  // en 0.64, nl 0.26
    ])
    func anUncertainEnglishTitleIsNotForeign(_ subject: String) {
        #expect(!TranscriptLanguage(code: "en").isForeign(subject))
    }

    @Test func aTitleInTheTranscriptsLanguageIsNotForeign() {
        #expect(!TranscriptLanguage(code: "it").isForeign("Piattaforma IA: decisione in sospeso"))
    }
}
