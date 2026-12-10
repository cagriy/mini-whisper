import Foundation
import Testing

import MWConfig
import MWMeetingPipeline
import MWMeetings
import MWSupport
import MWTestSupport
import MWTranscription
import MWUsage

/// Filing on every summary (design §5 Control flow, Summary): the request carries the project
/// list and the tags in use, and the reply's block is adopted into the meeting.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct MeetingControllerFilingTests {
    private static let keys: [KeyAccount: String] = [
        .speechmatics: MeetingHarness.key, .anthropic: MeetingHarness.key,
    ]
    private static let projects = [
        MeetingProject(name: "Northwind", hint: "the client portal"), MeetingProject(name: "Atlas"),
    ]
    private static let filedReply = """
        # Northwind rollout

        <filing>
        project: northwind
        tags: Billing, rollout plan
        new project: none
        </filing>

        ## Summary

        Shipped.
        """

    private static func filing(_ tags: [String]) -> MeetingFiling {
        var filing = MeetingFiling()
        filing.adopt(project: nil, tags: tags, suggestion: nil)
        return filing
    }

    /// The Northwind meeting, without its summary unless `summarised`, carrying `filing`.
    private static func northwind(summarised: Bool = false, filing: MeetingFiling? = nil) -> LoadedMeeting {
        var loaded = MeetingFixtures.northwind()
        if !summarised { loaded.meeting.summary = nil }
        if let filing { loaded.meeting.updateFiling(filing) }
        return loaded
    }

    /// Other stored meetings, whose tags are the ones in use.
    private static func others() -> [LoadedMeeting] {
        var first = MeetingFixtures.make(title: "Billing review")
        first.meeting.updateFiling(filing(["billing", "rollout plan"]))
        var second = MeetingFixtures.make(title: "Billing follow-up")
        second.meeting.updateFiling(filing(["billing"]))
        var test = MeetingFixtures.make(
            title: "Test call", test: TestCallTag(scenarioID: "sprint-planning", revision: 1, scenarioTitle: "Sprint planning")
        )
        test.meeting.updateFiling(filing(["never sent"]))
        return [first, second, test]
    }

    /// `meeting` opened among the others, with the events of opening it already pulled.
    private func opened(
        _ meeting: LoadedMeeting = MeetingControllerFilingTests.northwind(),
        reply: String = MeetingControllerFilingTests.filedReply,
        summarizer: FakeSummarizer? = nil,
        projects: [MeetingProject] = MeetingControllerFilingTests.projects
    ) async throws -> MeetingHarness {
        let harness = try await MeetingHarness(
            secrets: Self.keys, summarizer: summarizer ?? FakeSummarizer(result: SummaryResult(text: reply))
        ) { $0.meetingProjects = projects }
        for other in Self.others() { _ = try await harness.seed(other) }
        try await harness.controller.open(harness.seed(meeting))
        await harness.waitFor(.state(.stopped))
        return harness
    }

    private static func isTerminal(_ event: MeetingEvent) -> Bool {
        switch event {
        case .summary(.writing), .summary(.rewriting): false
        case .summary: true
        default: false
        }
    }

    private static func filings(_ events: [MeetingEvent]) -> [MeetingFiling] {
        events.compactMap { if case .filing(let filing) = $0 { filing } else { nil } }
    }

    private func onlyCall(_ harness: MeetingHarness) throws -> FakeSummarizer.Call {
        try #require(harness.summarizer.calls.count == 1)
        return harness.summarizer.calls[0]
    }

    // MARK: - The request

    @Test func theRequestCarriesTheConfiguredProjectsAndTheTagsInUse() async throws {
        let harness = try await opened()
        await harness.controller.summarise()

        let call = try onlyCall(harness)
        #expect(call.system.contains("project: <one name from the list between <projects> and </projects>"))
        #expect(call.user.contains("""
            <projects>
            - Northwind: the client portal
            - Atlas
            </projects>

            <tags>
            billing, rollout plan
            </tags>
            """))
    }

    @Test func aHandFixedProjectSendsNoListAndNoProjectRule() async throws {
        var filing = MeetingFiling()
        filing.setProject("Atlas")
        let harness = try await opened(Self.northwind(filing: filing))
        await harness.controller.summarise()

        let call = try onlyCall(harness)
        #expect(call.system.contains("<filing>\ntags: <up to five tags, separated by commas>\n</filing>"))
        #expect(!call.system.contains("project:"))
        #expect(!call.user.contains("<projects>"))
        #expect(call.user.contains("<tags>\nbilling, rollout plan\n</tags>"))
        #expect(harness.controller.meeting?.filing?.project == "Atlas")
    }

    @Test func aTestCallIsNeverFiled() async throws {
        let test = MeetingFixtures.make(
            segments: [Segment(speaker: 0, start: 1, end: 3, text: "Testing one two.", session: 1)],
            test: TestCallTag(scenarioID: "sprint-planning", revision: 1, scenarioTitle: "Sprint planning")
        )
        let harness = try await opened(test)
        await harness.controller.summarise()
        let events = await harness.waitFor(Self.isTerminal)

        let call = try onlyCall(harness)
        #expect(!call.system.contains("<filing>"))
        #expect(!call.user.contains("<projects>"))
        #expect(!call.user.contains("<tags>"))
        #expect(Self.filings(events).isEmpty)
        #expect(harness.controller.meeting?.filing == nil)
        #expect(try harness.stored().meeting.filing == nil)
    }

    // MARK: - The reply

    @Test func aReplyWithABlockFilesTheMeetingBeforeTheSummaryIsReady() async throws {
        let harness = try await opened()
        await harness.controller.summarise()
        let events = await harness.waitFor(Self.isTerminal)

        let filing = try #require(harness.controller.meeting?.filing)
        #expect(filing.asked)
        #expect(filing.project == "Northwind")
        #expect(!filing.projectByUser)
        #expect(filing.tags == ["billing", "rollout plan"])
        #expect(filing.suggestedProject == nil)
        #expect(try harness.stored().meeting.filing == filing)
        let entry = try #require(try harness.store.index().first { $0.id == MeetingFixtures.northwindID })
        #expect(entry.project == "Northwind")
        #expect(entry.tags == ["billing", "rollout plan"])

        let filingAt = try #require(events.firstIndex(of: .filing(filing)))
        let readyAt = try #require(events.firstIndex { if case .summary(.ready) = $0 { true } else { false } })
        #expect(filingAt < readyAt)
        guard case .summary(.ready(let summary)) = events[readyAt] else { return }
        #expect(summary.text == "## Summary\n\nShipped.")
    }

    @Test func aNewProjectIsKeptAsTheSuggestion() async throws {
        let reply = "# Orion kickoff\n\n<filing>\nproject: none\ntags: kickoff\nnew project: Orion\n</filing>\n\n## Summary"
        let harness = try await opened(reply: reply)
        await harness.controller.summarise()

        let filing = try #require(try harness.stored().meeting.filing)
        #expect(filing.project == nil)
        #expect(filing.suggestedProject == "Orion")
        #expect(filing.tags == ["kickoff"])
    }

    @Test func regenerateKeepsHandEditsAndReplacesTheModelsOtherTags() async throws {
        var seeded = MeetingFiling()
        seeded.adopt(project: nil, tags: ["old topic", "removed"], suggestion: nil)
        seeded.setProject("Atlas")
        seeded.addTag("hand tag")
        seeded.removeTag("removed")
        let reply = "# Rollout\n\n<filing>\ntags: removed, fresh topic\n</filing>\n\n## Summary"
        let harness = try await opened(Self.northwind(summarised: true, filing: seeded), reply: reply)

        await harness.controller.regenerateSummary()

        #expect(!(try onlyCall(harness)).user.contains("<projects>"))
        let filing = try #require(try harness.stored().meeting.filing)
        #expect(filing.project == "Atlas")
        #expect(filing.projectByUser)
        #expect(filing.tags == ["fresh topic", "hand tag"])
        #expect(filing.tagsRemoved == ["removed"])
    }

    @Test func aProjectRenamedWhileTheRequestRunsLeavesTheMeetingUnassigned() async throws {
        let harness = try await opened()
        harness.summarizer.hold()
        let request = Task { await harness.controller.summarise() }
        await harness.summarizer.waitForCalls(1)
        try await harness.config.update { @Sendable config in config.renameProject("Northwind", to: "Northwind Portal") }
        harness.summarizer.release()
        await request.value

        let filing = try #require(try harness.stored().meeting.filing)
        #expect(filing.project == nil)
        #expect(filing.tags == ["billing", "rollout plan"])
    }

    @Test func aReplyWithoutABlockLeavesTheFilingAsItWas() async throws {
        let seeded = Self.filing(["kept"])
        let harness = try await opened(Self.northwind(summarised: true, filing: seeded), reply: "# Rollout\n\n## Summary")
        await harness.controller.regenerateSummary()
        let events = await harness.waitFor(Self.isTerminal)

        #expect(Self.filings(events).isEmpty)
        #expect(harness.controller.meeting?.filing == seeded)
        #expect(try harness.stored().meeting.filing == seeded)
    }

    @Test func aBlockThatStoresNothingStillMarksTheMeetingAsked() async throws {
        let reply = "# Rollout\n\n<filing>\nproject: none\ntags:\nnew project: none\n</filing>\n\n## Summary"
        let harness = try await opened(reply: reply)
        await harness.controller.summarise()

        let stored = try harness.stored().meeting
        let filing = try #require(stored.filing)
        #expect(filing.asked)
        #expect(filing.project == nil)
        #expect(filing.tags.isEmpty)
        #expect(filing.suggestedProject == nil)
        #expect(!stored.awaitsFiling)
    }

    @Test func aReplyWithoutABlockLeavesAnUnfiledMeetingAwaitingFiling() async throws {
        let harness = try await opened(Self.northwind(summarised: true), reply: "# Rollout\n\n## Summary")
        await harness.controller.regenerateSummary()

        let stored = try harness.stored().meeting
        #expect(stored.filing == nil)
        #expect(stored.awaitsFiling)
    }

    @Test func aFailedSummaryChangesNothing() async throws {
        let seeded = Self.filing(["kept"])
        let harness = try await opened(
            Self.northwind(filing: seeded), summarizer: FakeSummarizer(failure: APIError.httpStatus(503))
        )
        await harness.controller.summarise()
        let events = await harness.waitFor(Self.isTerminal)

        #expect(Self.filings(events).isEmpty)
        #expect(try harness.stored().meeting.filing == seeded)
    }

    // MARK: - Opening

    @Test func openingAFiledMeetingEmitsItsFiling() async throws {
        let seeded = Self.filing(["kept"])
        let harness = try await MeetingHarness(secrets: Self.keys)
        try await harness.controller.open(harness.seed(Self.northwind(filing: seeded)))
        #expect(Self.filings(await harness.waitFor(.state(.stopped))) == [seeded])

        let unfiled = try await MeetingHarness(secrets: Self.keys)
        try await unfiled.controller.open(unfiled.seed(Self.northwind()))
        #expect(Self.filings(await unfiled.waitFor(.state(.stopped))).isEmpty)
    }

    // MARK: - Cost

    @Test func aStoppedMeetingsCostIncludesTheFilingCost() async throws {
        let introduction = Segment(
            speaker: 1, start: 0, end: 2, text: "My name is Kate Morgan.", session: 1, providerLabel: "S1"
        )
        var loaded = MeetingFixtures.make(segments: [introduction])
        loaded.meeting.speakers.append(SpeakerLabel(id: 1, name: "Speaker 1", providerKeys: ["1:S1"]))
        loaded.meeting.billing = Billing(
            engineSeconds: 60, costUSD: 0.5, replacedSummaryCostUSD: 0.25, namingCostUSD: 0.125, filingCostUSD: 0.0625
        )
        let kate = RawSuggestion(
            speaker: "S1", name: "Kate Morgan", confidence: "certain", kind: "self_introduction", turn: 1,
            quote: "My name is Kate Morgan"
        )
        let usage = TokenUsage(inputTokens: 1200, outputTokens: 90)
        let namer = FakeNameSuggester([.reply(NamingReply(suggestions: [kate], usage: usage))])
        // Applying needs both switches on, so this stays a suggestion.
        let harness = try await MeetingHarness.withNamer(namer) {
            $0.meetingNamingEnabled = false
            $0.meetingNamingAutoApply = true
        }
        try await harness.controller.open(harness.seed(loaded))
        await harness.waitFor(.state(.stopped))

        await harness.controller.suggestNames()

        let events = await harness.waitFor(.naming(.finished(.found(1))))
        let costs = events.filter { if case .cost = $0 { true } else { false } }
        let naming = Pricing.namingCost(usage, overrides: [:])
        #expect(costs == [.cost(0.5 + 0.25 + (0.125 + naming) + 0.0625)])
    }

    // MARK: - Logs

    @Test func logsCarryCountsAndNoNamesHintsOrTags() async throws {
        let sink = CapturingLogSink()
        let harness = try await opened()
        let bare = try await opened(Self.northwind(summarised: true), reply: "# Rollout\n\n## Summary")

        try await logging(to: sink) {
            await harness.controller.summarise()
            await bare.controller.regenerateSummary()
        }

        let filingLines = sink.lines.filter { $0.contains("filing") }
        #expect(filingLines == [
            "INFO meeting filing: project set, tags 2, suggestion no",
            "INFO meeting filing: the reply has no filing block",
        ])
        let text = sink.lines.joined(separator: "\n").lowercased()
        for secret in ["northwind", "client portal", "atlas", "billing", "rollout plan"] {
            #expect(!text.contains(secret), "log mentions \(secret)")
        }
    }
}
