import Foundation
import Testing

import MWConfig
import MWMeetingPipeline
import MWMeetings
import MWSupport
import MWTestSupport
import MWTranscription

/// The hand filing actions (design §5 Interfaces, Controller): project in any live or stopped
/// state, tags and the suggestion once stopped, and the Settings refile in any state.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct MeetingControllerFilingActionsTests {
    private static let full = "Up to 100 projects. Remove one in Settings › Meetings."
    private static let testTag = TestCallTag(scenarioID: "sprint-planning", revision: 1, scenarioTitle: "Sprint planning")

    private static func harness(
        projects: [MeetingProject] = [MeetingProject(name: "Atlas", hint: "the platform")],
        secrets: [KeyAccount: String] = [.speechmatics: MeetingHarness.key],
        summarizer: FakeSummarizer = FakeSummarizer(result: SummaryResult(text: "## Summary\n\nShipped."))
    ) async throws -> MeetingHarness {
        try await MeetingHarness(secrets: secrets, summarizer: summarizer) { $0.meetingProjects = projects }
    }

    /// A stored meeting carrying `filing`, opened, with the events of opening it pulled.
    private func opened(_ harness: MeetingHarness, filing: MeetingFiling? = nil, test: Bool = false) async throws {
        var loaded = MeetingFixtures.northwind()
        if test { loaded.meeting.test = Self.testTag }
        if let filing { loaded.meeting.updateFiling(filing) }
        try await harness.controller.open(harness.seed(loaded))
        await harness.waitFor(.state(.stopped))
    }

    private func nextFiling(_ harness: MeetingHarness) async -> MeetingFiling? {
        guard case .filing(let filing)? = await harness.waitFor({ if case .filing = $0 { true } else { false } }).last
        else { return nil }
        return filing
    }

    private func projectNames(_ harness: MeetingHarness) async -> [String] {
        await harness.config.load().meetingProjects.map(\.name)
    }

    private static func tagged(_ tags: [String], suggestion: String? = nil) -> MeetingFiling {
        var filing = MeetingFiling()
        filing.adopt(project: nil, tags: tags, suggestion: suggestion)
        return filing
    }

    // MARK: - Project

    @Test func setProjectWorksRecordingPausedAndStopped() async throws {
        let harness = try await Self.harness()
        try await harness.start()

        await harness.controller.setProject("Atlas")
        let recording = try #require(await nextFiling(harness))
        #expect(recording.project == "Atlas")
        #expect(recording.projectByUser)
        #expect(try harness.stored().meeting.filing == recording)

        await harness.controller.pause()
        await harness.controller.setProject("Orion")
        #expect(await nextFiling(harness)?.project == "Orion")

        await harness.controller.stop()
        await harness.controller.setProject(nil)
        let cleared = try #require(await nextFiling(harness))
        #expect(cleared.project == nil)
        #expect(cleared.projectByUser)
        #expect(try harness.stored().meeting.filing == cleared)
    }

    @Test func aNewNameIsAddedFirstAndAnExistingNameTakesItsConfiguredSpelling() async throws {
        let harness = try await Self.harness()
        try await opened(harness)

        await harness.controller.setProject("  Orion\tPhase 2 ")
        #expect(await nextFiling(harness)?.project == "Orion Phase 2")
        #expect(await harness.config.load().meetingProjects == [
            MeetingProject(name: "Atlas", hint: "the platform"), MeetingProject(name: "Orion Phase 2"),
        ])

        await harness.controller.setProject("atlas")
        #expect(await nextFiling(harness)?.project == "Atlas")
        #expect(await projectNames(harness) == ["Atlas", "Orion Phase 2"])
    }

    @Test func aFullListIsAnErrorAndTheMeetingStaysAsItWas() async throws {
        let hundred = (1...100).map { MeetingProject(name: "Project \($0)") }
        let harness = try await Self.harness(projects: hundred)
        try await opened(harness)

        await harness.controller.setProject("Orion")
        #expect(await harness.waitFor { if case .error = $0 { true } else { false } }.last == .error(Self.full))
        #expect(harness.controller.meeting?.filing == nil)
        #expect(try harness.stored().meeting.filing == nil)
        #expect(await harness.config.load().meetingProjects == hundred)

        // An existing name is no new project.
        await harness.controller.setProject("project 7")
        #expect(await nextFiling(harness)?.project == "Project 7")
    }

    @Test func aConfigWriteFailureIsAnErrorAndChangesNothing() async throws {
        let harness = try await Self.harness()
        try await opened(harness)
        let manager = FileManager.default
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: harness.directory.url.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: harness.directory.url.path) }

        await harness.controller.setProject("Orion")

        let error = await harness.waitFor { if case .error = $0 { true } else { false } }.last
        guard case .error(let message)? = error else {
            Issue.record("expected an error, got \(String(describing: error))")
            return
        }
        #expect(message.hasPrefix("Could not save the project ("))
        #expect(harness.controller.meeting?.filing == nil)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: harness.directory.url.path)
        #expect(try harness.stored().meeting.filing == nil)
        #expect(await projectNames(harness) == ["Atlas"])
    }

    // MARK: - Tags and the suggestion

    @Test func tagsAndTheSuggestionWaitForStop() async throws {
        let harness = try await Self.harness()
        try await harness.start()

        await harness.controller.addTag("billing")
        await harness.controller.removeTag("billing")
        await harness.controller.acceptProjectSuggestion()
        await harness.controller.dismissProjectSuggestion()

        #expect(harness.controller.meeting?.filing == nil)
        #expect(try harness.stored().meeting.filing == nil)
    }

    @Test func addTagSanitisesAndRefusesBadTextAndAThirteenthTag() async throws {
        let harness = try await Self.harness()
        try await opened(harness, filing: Self.tagged(["rollout"]))

        await harness.controller.addTag("far too many words here")
        await harness.controller.addTag("#Billing")
        let added = try #require(await nextFiling(harness))
        #expect(added.tags == ["rollout", "billing"])
        #expect(added.tagsAdded == ["billing"])
        #expect(try harness.stored().meeting.filing == added)

        for number in 3...12 { await harness.controller.addTag("tag \(number)") }
        #expect(harness.controller.meeting?.filing?.tags.count == 12)
        await harness.controller.addTag("thirteen")
        #expect(harness.controller.meeting?.filing?.tags.count == 12)
        #expect(try harness.stored().meeting.filing?.tags.contains("thirteen") == false)
    }

    @Test func removeTagRemembersTheRemoval() async throws {
        let harness = try await Self.harness()
        try await opened(harness, filing: Self.tagged(["rollout", "billing"]))

        await harness.controller.removeTag("rollout")

        let filing = try #require(await nextFiling(harness))
        #expect(filing.tags == ["billing"])
        #expect(filing.tagsRemoved == ["rollout"])
        #expect(try harness.stored().meeting.filing == filing)
    }

    @Test func acceptCreatesTheSuggestedProjectAndAssignsIt() async throws {
        let harness = try await Self.harness()
        try await opened(harness, filing: Self.tagged(["kickoff"], suggestion: "Orion"))

        await harness.controller.acceptProjectSuggestion()

        let filing = try #require(await nextFiling(harness))
        #expect(filing.project == "Orion")
        #expect(filing.projectByUser)
        #expect(filing.suggestedProject == nil)
        #expect(try harness.stored().meeting.filing == filing)
        #expect(await projectNames(harness) == ["Atlas", "Orion"])
    }

    @Test func acceptOnAFullListKeepsTheSuggestion() async throws {
        let hundred = (1...100).map { MeetingProject(name: "Project \($0)") }
        let harness = try await Self.harness(projects: hundred)
        let seeded = Self.tagged(["kickoff"], suggestion: "Orion")
        try await opened(harness, filing: seeded)

        await harness.controller.acceptProjectSuggestion()

        #expect(await harness.waitFor { if case .error = $0 { true } else { false } }.last == .error(Self.full))
        #expect(harness.controller.meeting?.filing == seeded)
        #expect(try harness.stored().meeting.filing == seeded)
    }

    @Test func dismissRecordsTheName() async throws {
        let harness = try await Self.harness()
        try await opened(harness, filing: Self.tagged(["kickoff"], suggestion: "Orion"))

        await harness.controller.dismissProjectSuggestion()

        let filing = try #require(await nextFiling(harness))
        #expect(filing.suggestedProject == nil)
        #expect(filing.declinedProjects == ["Orion"])
        #expect(try harness.stored().meeting.filing == filing)
        #expect(await projectNames(harness) == ["Atlas"])
    }

    // MARK: - Refile

    @Test func refileRenamesOrClearsInAnyStateWithoutTouchingTheConfig() async throws {
        let harness = try await Self.harness()
        try await harness.start()
        await harness.controller.setProject("Atlas")
        _ = await nextFiling(harness)

        await harness.controller.refile(from: "atlas", to: "Atlas Platform")
        let renamed = try #require(await nextFiling(harness))
        #expect(renamed.project == "Atlas Platform")
        #expect(renamed.projectByUser)

        await harness.controller.stop()
        await harness.controller.refile(from: "Atlas Platform", to: nil)
        let cleared = try #require(await nextFiling(harness))
        #expect(cleared.project == nil)
        #expect(!cleared.projectByUser)
        #expect(cleared.isEmpty)
        // An empty filing is not written (R16).
        #expect(try harness.stored().meeting.filing == nil)
        #expect(await projectNames(harness) == ["Atlas"])

        // Another project's meeting is left alone.
        await harness.controller.refile(from: "Orion", to: "Orion 2")
        #expect(harness.controller.meeting?.filing == nil)
    }

    // MARK: - With a summary in flight

    @Test func aProjectSetWhileASummaryRunsSurvivesTheReplyWhoseTagsMerge() async throws {
        let reply = "# Rollout\n\n<filing>\nproject: none\ntags: billing\nnew project: Orion\n</filing>\n\n## Summary"
        let harness = try await Self.harness(
            secrets: [.speechmatics: MeetingHarness.key, .anthropic: MeetingHarness.key],
            summarizer: FakeSummarizer(result: SummaryResult(text: reply))
        )
        var loaded = MeetingFixtures.northwind()
        loaded.meeting.summary = nil
        try await harness.controller.open(harness.seed(loaded))
        await harness.waitFor(.state(.stopped))
        harness.summarizer.hold()
        let request = Task { await harness.controller.summarise() }
        await harness.summarizer.waitForCalls(1)

        await harness.controller.setProject("Atlas")
        harness.summarizer.release()
        await request.value

        let filing = try #require(try harness.stored().meeting.filing)
        #expect(filing.project == "Atlas")
        #expect(filing.projectByUser)
        #expect(filing.suggestedProject == nil)
        #expect(filing.tags == ["billing"])
    }

    // MARK: - No meeting, test call, logs

    @Test func everyActionIsANoOpWithoutAMeetingAndOnATestCall() async throws {
        let empty = try await Self.harness()
        await empty.controller.setProject("Orion")
        await empty.controller.addTag("billing")
        await empty.controller.refile(from: "Atlas", to: "Atlas 2")
        #expect(empty.controller.meeting == nil)
        #expect(await projectNames(empty) == ["Atlas"])

        let test = try await Self.harness()
        try await opened(test, filing: nil, test: true)
        await test.controller.setProject("Orion")
        await test.controller.setProject(nil)
        await test.controller.addTag("billing")
        await test.controller.removeTag("billing")
        await test.controller.acceptProjectSuggestion()
        await test.controller.dismissProjectSuggestion()
        await test.controller.refile(from: "Atlas", to: "Atlas 2")
        #expect(test.controller.meeting?.filing == nil)
        #expect(try test.stored().meeting.filing == nil)
        #expect(await projectNames(test) == ["Atlas"])
    }

    @Test func logsCarryNoNamesOrTags() async throws {
        let sink = CapturingLogSink()
        let harness = try await Self.harness()
        try await opened(harness, filing: Self.tagged(["rollout"], suggestion: "Orion"))

        try await logging(to: sink) {
            await harness.controller.setProject("Nimbus")
            await harness.controller.setProject("Atlas")
            await harness.controller.addTag("billing")
            await harness.controller.removeTag("rollout")
            await harness.controller.refile(from: "Atlas", to: "Atlas Platform")
        }

        #expect(!sink.lines.isEmpty)
        let text = sink.lines.joined(separator: "\n").lowercased()
        for secret in ["nimbus", "atlas", "platform", "billing", "rollout", "orion"] {
            #expect(!text.contains(secret), "log mentions \(secret)")
        }
    }
}
