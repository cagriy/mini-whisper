import Foundation
import MWConfig
import Testing

@testable import MWMeetingPipeline

@Suite struct FilingReplyTests {
    private static let block = "<filing>\nproject: Northwind\ntags: billing, api design\nnew project: none\n</filing>"
    private static let parsed = FilingReply(project: "Northwind", tags: ["billing", "api design"], newProject: "none")

    // MARK: - Peel

    @Test func aBlockAfterTheTitleComesOutWithItsBlankLines() {
        let peeled = FilingReply.peel("# Rollout\n\n\(Self.block)\n\n## Summary\n\n- Ships.")
        #expect(peeled.text == "# Rollout\n\n## Summary\n\n- Ships.")
        #expect(peeled.filing == Self.parsed)
    }

    @Test func aBlockBeforeTheTitleLeavesTheTitleFirst() {
        let peeled = FilingReply.peel("\(Self.block)\n# Rollout\n\n## Summary")
        #expect(peeled.text == "# Rollout\n\n## Summary")
        #expect(peeled.filing == Self.parsed)
    }

    @Test func aBlockMidReplyOrAtTheEndComesOut() {
        let mid = FilingReply.peel("# Rollout\n## Summary\n\(Self.block)\n## Decisions\n\n- One.")
        #expect(mid.text == "# Rollout\n## Summary\n## Decisions\n\n- One.")
        #expect(mid.filing == Self.parsed)

        let end = FilingReply.peel("# Rollout\n\n## Summary\n\n- Ships.\n\n\(Self.block)\n")
        #expect(end.text == "# Rollout\n\n## Summary\n\n- Ships.")
        #expect(end.filing == Self.parsed)
    }

    @Test func anUnterminatedBlockEndsBeforeTheFirstLineThatIsNoKey() {
        let peeled = FilingReply.peel("# Rollout\n\n<filing>\nproject: Atlas\ntags: billing\n\n## Summary")
        #expect(peeled.text == "# Rollout\n\n## Summary")
        #expect(peeled.filing == FilingReply(project: "Atlas", tags: ["billing"], newProject: nil))

        let tight = FilingReply.peel("# Rollout\n<filing>\ntags: billing\n## Summary")
        #expect(tight.text == "# Rollout\n## Summary")
        #expect(tight.filing == FilingReply(project: nil, tags: ["billing"], newProject: nil))
    }

    @Test func anUnterminatedBlockNeverReachesTheNextBlocksClosingTag() {
        let peeled = FilingReply.peel("<filing>\ntags: billing\n# Rollout\n\n## Summary\n\n\(Self.block)")
        #expect(peeled.text == "# Rollout\n\n## Summary\n\n\(Self.block)")
        #expect(peeled.filing == FilingReply(project: nil, tags: ["billing"], newProject: nil))
    }

    @Test func noBlockLeavesTheReplyUnchanged() {
        let reply = "# Rollout\n\n## Summary\n\n- Ships.\n"
        let peeled = FilingReply.peel(reply)
        #expect(peeled.text == reply)
        #expect(peeled.filing == nil)
    }

    @Test func aBlockInACodeFenceComesOutAndTheEmptyFenceStays() {
        let peeled = FilingReply.peel("# Rollout\n\n```\n\(Self.block)\n```\n\n## Summary")
        #expect(peeled.text == "# Rollout\n\n```\n```\n\n## Summary")
        #expect(peeled.filing == Self.parsed)
    }

    @Test func keysAndTagNamesIgnoreCaseAndUnknownLinesAreDropped() {
        let peeled = FilingReply.peel(
            "# Rollout\n\n<FILING>\nProject: Atlas\nmood: upbeat\nTAGS: Billing,  Rollout \nNew Project: Orion\n</Filing>\n\n## Summary"
        )
        #expect(peeled.text == "# Rollout\n\n## Summary")
        #expect(peeled.filing == FilingReply(project: "Atlas", tags: ["Billing", "Rollout"], newProject: "Orion"))
    }

    @Test func onlyTheFirstBlockIsRead() {
        let peeled = FilingReply.peel("\(Self.block)\n# Rollout\n\n<filing>\nproject: Atlas\n</filing>")
        #expect(peeled.filing == Self.parsed)
        #expect(peeled.text.hasPrefix("# Rollout\n\n"))
    }

    // MARK: - Resolved

    private static let listed = [MeetingProject(name: "Northwind"), MeetingProject(name: "Atlas")]
    private static let request = FilingRequest(projects: listed, vocabulary: [])

    private func resolved(
        _ reply: FilingReply,
        request: FilingRequest = Self.request,
        current: [MeetingProject] = Self.listed,
        declined: [String] = []
    ) -> (project: String?, tags: [String], suggestion: String?) {
        reply.resolved(for: request, current: current, declined: declined)
    }

    @Test func aListedNameResolvesToTheConfiguredSpelling() {
        let result = resolved(
            FilingReply(project: "northwind", tags: [], newProject: nil),
            current: [MeetingProject(name: "NorthWind"), MeetingProject(name: "Atlas")]
        )
        #expect(result.project == "NorthWind")
        #expect(result.suggestion == nil)
    }

    @Test func anUnlistedNameOrAProjectDeletedSinceTheRequestIsNoProject() {
        #expect(resolved(FilingReply(project: "Orion", tags: [], newProject: nil)).project == nil)
        let deleted = resolved(
            FilingReply(project: "Atlas", tags: [], newProject: nil), current: [MeetingProject(name: "Northwind")]
        )
        #expect(deleted.project == nil)
        // Configured now but not in the request's list.
        let added = resolved(
            FilingReply(project: "Orion", tags: [], newProject: nil),
            current: Self.listed + [MeetingProject(name: "Orion")]
        )
        #expect(added.project == nil)
    }

    @Test func noneOrAnEmptyValueIsNoProject() {
        #expect(resolved(FilingReply(project: "none", tags: [], newProject: nil)).project == nil)
        #expect(resolved(FilingReply(project: "None", tags: [], newProject: nil)).project == nil)
        #expect(resolved(FilingReply(project: "", tags: [], newProject: nil)).project == nil)
        #expect(resolved(FilingReply(project: nil, tags: [], newProject: nil)).project == nil)
    }

    @Test func aProjectNamedNoneWinsOverTheWord() {
        let list = [MeetingProject(name: "None")]
        let result = resolved(
            FilingReply(project: "none", tags: [], newProject: "none"),
            request: FilingRequest(projects: list, vocabulary: []),
            current: list
        )
        #expect(result.project == "None")
        #expect(result.suggestion == nil)
    }

    @Test func aSuggestionIsSanitisedAndOfferedOnlyWithoutAProject() {
        let offered = resolved(FilingReply(project: "none", tags: [], newProject: "  Orion\tPhase  2 "))
        #expect(offered.project == nil)
        #expect(offered.suggestion == "Orion Phase 2")

        let filed = resolved(FilingReply(project: "Atlas", tags: [], newProject: "Orion"))
        #expect(filed.project == "Atlas")
        #expect(filed.suggestion == nil)

        #expect(resolved(FilingReply(project: nil, tags: [], newProject: "none")).suggestion == nil)
        #expect(resolved(FilingReply(project: nil, tags: [], newProject: " ")).suggestion == nil)
    }

    @Test func anEmptyListStillAllowsASuggestion() {
        let result = resolved(
            FilingReply(project: nil, tags: [], newProject: "Orion"),
            request: FilingRequest(projects: [], vocabulary: []),
            current: []
        )
        #expect(result.suggestion == "Orion")
    }

    @Test func aSuggestionEqualToAListedProjectBecomesTheProject() {
        let result = resolved(FilingReply(project: "none", tags: [], newProject: "atlas"))
        #expect(result.project == "Atlas")
        #expect(result.suggestion == nil)
    }

    @Test func aDeclinedSuggestionIsDropped() {
        let result = resolved(FilingReply(project: nil, tags: [], newProject: "orion"), declined: ["Orion"])
        #expect(result.project == nil)
        #expect(result.suggestion == nil)
    }

    @Test func aHandFixedProjectTakesNothingFromTheReply() {
        let result = resolved(
            FilingReply(project: "Atlas", tags: ["billing"], newProject: "Orion"),
            request: FilingRequest(projects: nil, vocabulary: [])
        )
        #expect(result.project == nil)
        #expect(result.suggestion == nil)
        #expect(result.tags == ["billing"])
    }

    @Test func tagsPassTagTextWithoutDuplicatesAndAreCutToFive() {
        let bad = resolved(FilingReply(
            project: nil, tags: ["Billing", "#API Design", "far too many words here", "billing", "", "<b>"], newProject: nil
        ))
        #expect(bad.tags == ["billing", "api design", "b"])

        let many = resolved(FilingReply(project: nil, tags: ["a", "b", "c", "d", "e", "f", "g"], newProject: nil))
        #expect(many.tags == ["a", "b", "c", "d", "e"])
    }
}
