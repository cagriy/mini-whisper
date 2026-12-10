import Foundation
import MWTestSupport
import Testing

import MWMeetings

@Suite struct MeetingFilingTests {
    private func encoded(_ filing: MeetingFiling) throws -> String {
        String(decoding: try MeetingCoding.encoder().encode(filing), as: UTF8.self)
    }

    private func decoded(_ json: String) throws -> MeetingFiling {
        try MeetingCoding.decoder().decode(MeetingFiling.self, from: Data(json.utf8))
    }

    // MARK: Project

    @Test func setProjectIsTheUsersChoiceAndDropsTheSuggestion() {
        var filing = MeetingFiling(suggestedProject: "Gamma")
        filing.setProject("Alpha")
        #expect(filing.project == "Alpha")
        #expect(filing.projectByUser)
        #expect(filing.suggestedProject == nil)
    }

    @Test func clearProjectIsAHandClear() {
        var filing = MeetingFiling(project: "Alpha", suggestedProject: "Gamma")
        filing.clearProject()
        #expect(filing.project == nil)
        #expect(filing.projectByUser)
        #expect(filing.suggestedProject == nil)
        #expect(!filing.isEmpty)
    }

    // MARK: Tags

    @Test func addTagAppendsToTagsAndTagsAdded() {
        var filing = MeetingFiling(tags: ["budget"])
        let changed = filing.addTag("Hiring")
        #expect(changed)
        #expect(filing.tags == ["budget", "hiring"])
        #expect(filing.tagsAdded == ["hiring"])
    }

    @Test func addTagIsANoOpWhenPresent() {
        var filing = MeetingFiling(tags: ["budget"])
        let changed = filing.addTag("#Budget")
        #expect(!changed)
        #expect(filing.tags == ["budget"])
        #expect(filing.tagsAdded == [])
    }

    @Test func addTagRefusesTextTagTextRejects() {
        var filing = MeetingFiling()
        let changed = filing.addTag("one two three four")
        #expect(!changed)
        #expect(filing.isEmpty)
    }

    @Test func addTagIsANoOpAtTwelve() {
        var filing = MeetingFiling()
        for index in 1...12 { filing.addTag("tag \(index)") }
        let changed = filing.addTag("tag 13")
        #expect(!changed)
        #expect(filing.tags.count == 12)
        #expect(MeetingFiling.maximumTags == 12)
    }

    @Test func addTagUnRemovesIt() {
        var filing = MeetingFiling(tags: ["budget"])
        filing.removeTag("budget")
        let changed = filing.addTag("budget")
        #expect(changed)
        #expect(filing.tagsRemoved == [])
        #expect(filing.tags == ["budget"])
    }

    @Test func removeTagTakesItOutAndRemembersIt() {
        var filing = MeetingFiling(tags: ["budget", "hiring"], tagsAdded: ["hiring"])
        filing.removeTag("hiring")
        #expect(filing.tags == ["budget"])
        #expect(filing.tagsAdded == [])
        #expect(filing.tagsRemoved == ["hiring"])
    }

    @Test func removeTagOfAnAbsentTagChangesNothing() {
        var filing = MeetingFiling(tags: ["budget"])
        filing.removeTag("hiring")
        #expect(filing == MeetingFiling(tags: ["budget"]))
    }

    @Test func tagsRemovedKeepsTheLatestFifty() {
        var filing = MeetingFiling()
        for index in 1...55 {
            filing.addTag("tag \(index)")
            filing.removeTag("tag \(index)")
        }
        #expect(filing.tagsRemoved.count == 50)
        #expect(filing.tagsRemoved.first == "tag 6")
        #expect(filing.tagsRemoved.last == "tag 55")
    }

    // MARK: Adopt

    @Test func adoptTakesTheModelsProjectSuggestionAndTags() {
        var filing = MeetingFiling()
        filing.adopt(project: "Alpha", tags: ["budget", "hiring"], suggestion: nil)
        #expect(filing.project == "Alpha")
        #expect(!filing.projectByUser)
        #expect(filing.tags == ["budget", "hiring"])

        filing.adopt(project: nil, tags: [], suggestion: "Gamma")
        #expect(filing.project == nil)
        #expect(filing.suggestedProject == "Gamma")
        #expect(filing.tags == [])
    }

    @Test func adoptKeepsAHandSetProject() {
        var filing = MeetingFiling()
        filing.setProject("Alpha")
        filing.adopt(project: "Beta", tags: ["budget"], suggestion: "Gamma")
        #expect(filing.project == "Alpha")
        #expect(filing.projectByUser)
        #expect(filing.suggestedProject == nil)
        #expect(filing.tags == ["budget"])
    }

    @Test func adoptKeepsAHandClearedProject() {
        var filing = MeetingFiling(project: "Alpha")
        filing.clearProject()
        filing.adopt(project: "Beta", tags: [], suggestion: "Gamma")
        #expect(filing.project == nil)
        #expect(filing.projectByUser)
        #expect(filing.suggestedProject == nil)
    }

    @Test func adoptCutsTheModelsTagsToFive() {
        var filing = MeetingFiling()
        filing.adopt(project: nil, tags: ["a", "b", "c", "d", "e", "f", "g"], suggestion: nil)
        #expect(filing.tags == ["a", "b", "c", "d", "e"])
        #expect(MeetingFiling.maximumModelTags == 5)
    }

    /// R9: Regenerate keeps the hand-set project and hand-added tags, never re-adds a hand-removed
    /// tag, and replaces the model's other tags.
    @Test func regenerateMergesWithHandEdits() {
        var filing = MeetingFiling()
        filing.adopt(project: "Alpha", tags: ["budget", "hiring", "q3"], suggestion: nil)
        filing.setProject("Beta")
        filing.addTag("launch")
        filing.removeTag("hiring")

        filing.adopt(project: "Alpha", tags: ["hiring", "roadmap", "launch", "budget"], suggestion: "Gamma")

        #expect(filing.project == "Beta")
        #expect(filing.projectByUser)
        #expect(filing.tags == ["roadmap", "launch", "budget"])
        #expect(filing.tagsAdded == ["launch"])
        #expect(filing.tagsRemoved == ["hiring"])
    }

    @Test func adoptAppendsHandAddedTagsAfterTheModelsAndCutsToTwelve() throws {
        var filing = MeetingFiling()
        for index in 1...10 { filing.addTag("mine \(index)") }
        filing.adopt(project: nil, tags: ["a", "b", "c", "d", "e"], suggestion: nil)
        try #require(filing.tags.count == 12)
        #expect(filing.tags.prefix(5) == ["a", "b", "c", "d", "e"])
        #expect(filing.tags[5] == "mine 1")
    }

    @Test func adoptDropsRemovedTagsBeforeCuttingToFive() {
        var filing = MeetingFiling(tagsRemoved: ["a"])
        filing.adopt(project: nil, tags: ["a", "b", "c", "d", "e", "f"], suggestion: nil)
        #expect(filing.tags == ["b", "c", "d", "e", "f"])
    }

    // MARK: Suggestion

    @Test func acceptSuggestionAssignsIt() {
        var filing = MeetingFiling(suggestedProject: "Gamma")
        let changed = filing.acceptSuggestion()
        #expect(changed)
        #expect(filing.project == "Gamma")
        #expect(filing.projectByUser)
        #expect(filing.suggestedProject == nil)
    }

    @Test func acceptSuggestionWithoutOneChangesNothing() {
        var filing = MeetingFiling(project: "Alpha")
        let changed = filing.acceptSuggestion()
        #expect(!changed)
        #expect(filing == MeetingFiling(project: "Alpha"))
    }

    @Test func dismissSuggestionRemembersTheName() {
        var filing = MeetingFiling(suggestedProject: "Gamma")
        filing.dismissSuggestion()
        #expect(filing.suggestedProject == nil)
        #expect(filing.declinedProjects == ["Gamma"])
        #expect(filing.project == nil)
        #expect(!filing.projectByUser)
    }

    @Test func declinedProjectsKeepsTheLatestTwenty() {
        var filing = MeetingFiling()
        for index in 1...25 {
            filing.adopt(project: nil, tags: [], suggestion: "Project \(index)")
            filing.dismissSuggestion()
        }
        #expect(filing.declinedProjects.count == 20)
        #expect(filing.declinedProjects.first == "Project 6")
        #expect(filing.declinedProjects.last == "Project 25")
    }

    // MARK: Refile

    @Test func refileRenamesAndKeepsTheUsersMark() {
        var filing = MeetingFiling()
        filing.setProject("Alpha")
        let changed = filing.refile(from: "ALPHA", to: "Omega")
        #expect(changed)
        #expect(filing.project == "Omega")
        #expect(filing.projectByUser)
    }

    @Test func refileRenamesTheModelsChoice() {
        var filing = MeetingFiling(project: "Alpha")
        let changed = filing.refile(from: "Alpha", to: "Omega")
        #expect(changed)
        #expect(filing.project == "Omega")
        #expect(!filing.projectByUser)
    }

    @Test func refileDeleteClearsAndLetsASummaryFileItAgain() {
        var filing = MeetingFiling(tags: ["budget"])
        filing.setProject("Alpha")
        let changed = filing.refile(from: "alpha", to: nil)
        #expect(changed)
        #expect(filing.project == nil)
        #expect(!filing.projectByUser)
        #expect(filing.tags == ["budget"])
    }

    @Test func refileOfAnotherProjectChangesNothing() {
        var filing = MeetingFiling(project: "Beta")
        let renamed = filing.refile(from: "Alpha", to: "Omega")
        let deleted = filing.refile(from: "Alpha", to: nil)
        #expect(!renamed)
        #expect(!deleted)
        #expect(filing == MeetingFiling(project: "Beta"))
    }

    // MARK: isEmpty and coding

    @Test func isEmptyOnlyWithNothingSet() {
        #expect(MeetingFiling().isEmpty)
        #expect(!MeetingFiling(project: "Alpha").isEmpty)
        #expect(!MeetingFiling(projectByUser: true).isEmpty)
        #expect(!MeetingFiling(suggestedProject: "Gamma").isEmpty)
        #expect(!MeetingFiling(declinedProjects: ["Gamma"]).isEmpty)
        #expect(!MeetingFiling(tags: ["budget"]).isEmpty)
        #expect(!MeetingFiling(tagsRemoved: ["budget"]).isEmpty)
    }

    @Test func codingLeavesOutNilFalseAndEmpty() throws {
        #expect(try encoded(MeetingFiling()) == "{}")
        #expect(try encoded(MeetingFiling(project: "Alpha", tags: ["budget"])) == #"{"project":"Alpha","tags":["budget"]}"#)
    }

    @Test func codingRoundTripsEveryKey() throws {
        let filing = MeetingFiling(
            project: "Alpha", projectByUser: true, suggestedProject: "Gamma", declinedProjects: ["Delta"],
            tags: ["budget", "hiring"], tagsAdded: ["hiring"], tagsRemoved: ["q3"], asked: true
        )
        let json = try encoded(filing)
        #expect(json == """
            {"asked":true,"declinedProjects":["Delta"],"project":"Alpha","projectByUser":true,\
            "suggestedProject":"Gamma","tags":["budget","hiring"],"tagsAdded":["hiring"],"tagsRemoved":["q3"]}
            """)
        #expect(try decoded(json) == filing)
    }

    @Test func decodesAnEmptyObject() throws {
        #expect(try decoded("{}") == MeetingFiling())
    }

    // MARK: Asked

    @Test func adoptMarksTheFilingAskedEvenWhenItStoresNothing() {
        var filing = MeetingFiling()
        #expect(!filing.asked)

        filing.adopt(project: nil, tags: [], suggestion: nil)

        #expect(filing.asked)
        #expect(filing.project == nil)
        #expect(filing.suggestedProject == nil)
        #expect(filing.tags.isEmpty)
    }

    @Test func askedAloneIsNotEmpty() {
        #expect(!MeetingFiling(asked: true).isEmpty)
    }

    @Test func askedRoundTripsAndIsWrittenOnlyWhenTrue() throws {
        let json = try encoded(MeetingFiling(asked: true))
        #expect(json == #"{"asked":true}"#)
        #expect(try decoded(json) == MeetingFiling(asked: true))
        #expect(try encoded(MeetingFiling(tags: ["budget"], asked: false)) == #"{"tags":["budget"]}"#)
    }

    @Test func aFilingWithoutAskedDecodesUnasked() throws {
        #expect(try decoded(#"{"project":"Alpha"}"#).asked == false)
    }
}
