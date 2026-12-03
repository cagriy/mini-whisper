import Testing

@testable import MWConfig

@Suite struct ProjectNameTests {
    @Test func turnsControlCharactersAndNewlinesIntoSpaces() {
        #expect(ProjectName.sanitised("Q3\nlaunch\tplan\u{0007}x") == "Q3 launch plan x")
    }

    @Test func collapsesWhitespaceAndTrims() {
        #expect(ProjectName.sanitised("  Northwind    renewal \r\n ") == "Northwind renewal")
    }

    @Test func cutsToSixtyCharacters() throws {
        let name = try #require(ProjectName.sanitised(String(repeating: "é", count: 75)))
        #expect(name.count == 60)
        #expect(ProjectName.maximumLength == 60)
    }

    @Test func cutDoesNotLeaveATrailingSpace() {
        let long = String(repeating: "a", count: 59) + " bcd"
        #expect(ProjectName.sanitised(long) == String(repeating: "a", count: 59))
    }

    @Test func emptyIsNil() {
        #expect(ProjectName.sanitised("") == nil)
        #expect(ProjectName.sanitised(" \n\t ") == nil)
    }

    @Test func sameIgnoresCase() {
        #expect(ProjectName.same("Alpha", "aLPHA"))
        #expect(ProjectName.same("Ärger", "ärger"))
        #expect(!ProjectName.same("Alpha", "Alpha 2"))
    }
}
