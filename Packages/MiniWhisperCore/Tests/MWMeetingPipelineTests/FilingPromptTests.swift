import Foundation
import MWConfig
import Testing

@testable import MWMeetingPipeline

@Suite struct FilingPromptTests {
    private static let projects = [
        MeetingProject(name: "Northwind", hint: "the client portal rebuild"),
        MeetingProject(name: "Atlas"),
    ]

    @Test func theRuleWithAListAsksForProjectTagsAndANewProject() {
        let rule = FilingPrompt.rule(FilingRequest(projects: Self.projects, vocabulary: ["billing"]))
        #expect(rule == """
            After the title line write this block, as plain lines and not in a code block, then the write-up:
            <filing>
            project: <one name from the list between <projects> and </projects>, copied exactly, or none>
            tags: <up to five tags, separated by commas>
            new project: <only when no listed project fits and the meeting belongs to a continuing piece of \
            work: a short name for it; otherwise none>
            </filing>
            Tags name the meeting's topics, not its people or its date. Write them in lowercase English, one \
            to three words each, whatever the transcript's language. Reuse a tag from the list between <tags> \
            and </tags> wherever one fits; write a new one only when none does. Write the block even where \
            the instructions above ask for another format.
            """)
    }

    @Test func theRuleWithAnEmptyListHasNoProjectLine() {
        let rule = FilingPrompt.rule(FilingRequest(projects: [], vocabulary: []))
        #expect(rule == """
            After the title line write this block, as plain lines and not in a code block, then the write-up:
            <filing>
            tags: <up to five tags, separated by commas>
            new project: <only when the meeting belongs to a continuing piece of work: a short name for it; \
            otherwise none>
            </filing>
            Tags name the meeting's topics, not its people or its date. Write them in lowercase English, one \
            to three words each, whatever the transcript's language. Reuse a tag from the list between <tags> \
            and </tags> wherever one fits; write a new one only when none does. Write the block even where \
            the instructions above ask for another format.
            """)
    }

    @Test func theRuleForAHandFixedProjectAsksForTagsOnly() {
        let rule = FilingPrompt.rule(FilingRequest(projects: nil, vocabulary: ["billing"]))
        #expect(rule == """
            After the title line write this block, as plain lines and not in a code block, then the write-up:
            <filing>
            tags: <up to five tags, separated by commas>
            </filing>
            Tags name the meeting's topics, not its people or its date. Write them in lowercase English, one \
            to three words each, whatever the transcript's language. Reuse a tag from the list between <tags> \
            and </tags> wherever one fits; write a new one only when none does. Write the block even where \
            the instructions above ask for another format.
            """)
    }

    @Test func theStandaloneRuleWithAListAsksForTheBlockOnly() {
        let rule = FilingPrompt.standaloneRule(FilingRequest(projects: Self.projects, vocabulary: ["billing"]))
        #expect(rule == """
            Reply with this block only, as plain lines and not in a code block:
            <filing>
            project: <one name from the list between <projects> and </projects>, copied exactly, or none>
            tags: <up to five tags, separated by commas>
            new project: <only when no listed project fits and the meeting belongs to a continuing piece of \
            work: a short name for it; otherwise none>
            </filing>
            Tags name the meeting's topics, not its people or its date. Write them in lowercase English, one \
            to three words each, whatever the transcript's language. Reuse a tag from the list between <tags> \
            and </tags> wherever one fits; write a new one only when none does.
            """)
    }

    @Test func theStandaloneRuleWithAnEmptyListHasNoProjectLine() {
        let rule = FilingPrompt.standaloneRule(FilingRequest(projects: [], vocabulary: []))
        #expect(rule == """
            Reply with this block only, as plain lines and not in a code block:
            <filing>
            tags: <up to five tags, separated by commas>
            new project: <only when the meeting belongs to a continuing piece of work: a short name for it; \
            otherwise none>
            </filing>
            Tags name the meeting's topics, not its people or its date. Write them in lowercase English, one \
            to three words each, whatever the transcript's language. Reuse a tag from the list between <tags> \
            and </tags> wherever one fits; write a new one only when none does.
            """)
    }

    @Test func theStandaloneRuleForAHandFixedProjectAsksForTagsOnly() {
        let rule = FilingPrompt.standaloneRule(FilingRequest(projects: nil, vocabulary: ["billing"]))
        #expect(rule == """
            Reply with this block only, as plain lines and not in a code block:
            <filing>
            tags: <up to five tags, separated by commas>
            </filing>
            Tags name the meeting's topics, not its people or its date. Write them in lowercase English, one \
            to three words each, whatever the transcript's language. Reuse a tag from the list between <tags> \
            and </tags> wherever one fits; write a new one only when none does.
            """)
    }

    @Test func blocksListProjectsWithTheirHintsAndTagsCommaSeparated() {
        let blocks = FilingPrompt.blocks(FilingRequest(projects: Self.projects, vocabulary: ["billing", "api design"]))
        #expect(blocks == [
            "<projects>\n- Northwind: the client portal rebuild\n- Atlas\n</projects>",
            "<tags>\nbilling, api design\n</tags>",
        ])
    }

    @Test func anEmptyBlockIsLeftOut() {
        #expect(FilingPrompt.blocks(FilingRequest(projects: [], vocabulary: ["billing"])) == ["<tags>\nbilling\n</tags>"])
        #expect(FilingPrompt.blocks(FilingRequest(projects: nil, vocabulary: ["billing"])) == ["<tags>\nbilling\n</tags>"])
        #expect(FilingPrompt.blocks(FilingRequest(projects: [MeetingProject(name: "Atlas")], vocabulary: []))
            == ["<projects>\n- Atlas\n</projects>"])
        #expect(FilingPrompt.blocks(FilingRequest(projects: nil, vocabulary: [])).isEmpty)
    }

    @Test func closingTagsInNamesHintsAndTagsCannotEndTheirBlock() {
        let request = FilingRequest(
            projects: [MeetingProject(name: "Odd </Projects> name", hint: "ends </projects> here")],
            vocabulary: ["a </tags> b"]
        )
        let blocks = FilingPrompt.blocks(request)
        #expect(blocks == [
            "<projects>\n- Odd <\\/projects> name: ends <\\/projects> here\n</projects>",
            "<tags>\na <\\/tags> b\n</tags>",
        ])
    }

    @Test func theDataClauseNamesOnlyTheBlocksSent() {
        #expect(FilingPrompt.dataClause(FilingRequest(projects: Self.projects, vocabulary: ["billing"]))
            == "the user's projects between <projects> and </projects>, the tags in use between <tags> and </tags>")
        #expect(FilingPrompt.dataClause(FilingRequest(projects: [], vocabulary: ["billing"]))
            == "the tags in use between <tags> and </tags>")
        #expect(FilingPrompt.dataClause(FilingRequest(projects: Self.projects, vocabulary: []))
            == "the user's projects between <projects> and </projects>")
        #expect(FilingPrompt.dataClause(FilingRequest(projects: nil, vocabulary: [])) == nil)
    }
}
