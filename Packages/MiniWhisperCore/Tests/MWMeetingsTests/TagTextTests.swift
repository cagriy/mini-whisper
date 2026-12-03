import Testing

import MWMeetings

@Suite struct TagTextTests {
    @Test func lowercases() {
        #expect(TagText.sanitised("Budget Review") == "budget review")
    }

    @Test func dropsOneLeadingHash() {
        #expect(TagText.sanitised("#Infra") == "infra")
        #expect(TagText.sanitised("  #infra") == "infra")
        #expect(TagText.sanitised("##infra") == "#infra")
        #expect(TagText.sanitised("c#") == "c#")
    }

    @Test func keepsLettersDigitsSpacesAndTheAllowedMarks() {
        #expect(TagText.sanitised("q3 r&d c++ v1.2 ci/cd e-mail") == nil)  // over three words
        #expect(TagText.sanitised("r&d c++/v1.2") == "r&d c++/v1.2")
        #expect(TagText.sanitised("e-mail") == "e-mail")
    }

    @Test func dropsOtherCharacters() {
        #expect(TagText.sanitised("road_map!") == "roadmap")
        #expect(TagText.sanitised("\"launch\" (plan)") == "launch plan")
        #expect(TagText.sanitised("<tags>") == "tags")
    }

    @Test func collapsesWhitespace() {
        #expect(TagText.sanitised("  hiring \n\t plan  ") == "hiring plan")
    }

    @Test func emptyIsNil() {
        #expect(TagText.sanitised("") == nil)
        #expect(TagText.sanitised("  ") == nil)
        #expect(TagText.sanitised("#") == nil)
        #expect(TagText.sanitised("!!!") == nil)
    }

    @Test func overThirtyCharactersIsNil() {
        #expect(TagText.sanitised(String(repeating: "a", count: 30)) == String(repeating: "a", count: 30))
        #expect(TagText.sanitised(String(repeating: "a", count: 31)) == nil)
        #expect(TagText.maximumLength == 30)
    }

    @Test func overThreeWordsIsNil() {
        #expect(TagText.sanitised("one two three") == "one two three")
        #expect(TagText.sanitised("one two three four") == nil)
    }

    @Test func nonLatinLettersAreKept() {
        #expect(TagText.sanitised("Café Ärger") == "café ärger")
        #expect(TagText.sanitised("日本 市場") == "日本 市場")
    }
}
