import Foundation
import MWConfig
import MWMeetings
import MWSupport
import MWTestSupport
import MWTranscription
import MWUsage
import Testing

@testable import MWMeetingPipeline

/// One Tag older meetings run (design §5 Control flow, Tag older meetings 3; R23–R29).
@Suite(.timeLimit(.minutes(1))) struct FilingBackfillTests {
    private static let projects = [MeetingProject(name: "Harbour", hint: "the pier rebuild"), MeetingProject(name: "Lantern")]
    /// Prices an input token at one dollar and an output token at nothing.
    private static let inputOnly = ["claude-sonnet-5-5_in": 1_000_000.0, "claude-sonnet-5-5_out": 0]
    /// Three dollars under `inputOnly`.
    private static let tokens = TokenUsage(inputTokens: 3, outputTokens: 1)

    private struct Overloaded: LocalizedError {
        var errorDescription: String? { "The service is overloaded." }
    }

    /// A locked value the test and the run's closures share.
    private final class Box<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Value
        init(_ value: Value) { stored = value }
        var value: Value {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }

    private struct Fixture {
        let directory: TempDirectory
        let store: MeetingStore
        let config: ConfigStore
        let usage = FakeUsageStore()
        let summarizer: FakeSummarizer
        let backfill: FilingBackfill

        init(
            _ meetings: [Meeting],
            summarizer: FakeSummarizer,
            held: @escaping @Sendable () async -> Set<UUID> = { [] }
        ) async throws {
            directory = try TempDirectory()
            store = MeetingStore(directory: directory.file("meetings"))
            config = ConfigStore(directory: directory.url, watcher: NoFileWatcher())
            try await config.update {
                $0.meetingProjects = FilingBackfillTests.projects
                $0.pricingOverrides = FilingBackfillTests.inputOnly
            }
            for meeting in meetings { try await store.create(meeting) }
            self.summarizer = summarizer
            backfill = FilingBackfill(store: store, config: config, client: summarizer, usage: usage, held: held)
        }

        func run(_ progress: @escaping @Sendable (Int, Int) async -> Void = { _, _ in }) async -> BackfillResult {
            await backfill.run(progress: progress)
        }

        func stored(_ number: Int) throws -> Meeting {
            try store.meeting(FilingBackfillTests.id(number))
        }
    }

    private static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012x", number))!
    }

    /// Kept, ended, summarised and never filed. Meeting 1 is the newest, so index order is 1, 2, 3…
    private static func candidate(_ number: Int, _ change: (inout Meeting) -> Void = { _ in }) -> Meeting {
        var meeting = MeetingFixtures.make(
            id: id(number),
            title: "Pier sync \(number)",
            startedAt: Date(timeIntervalSince1970: 1_794_222_000 - Double(number) * 86_400)
        ).meeting
        meeting.endedAt = meeting.startedAt.addingTimeInterval(1800)
        meeting.summary = Summary(
            text: "## Pier\n\n- Opens in May.", model: "claude-sonnet-5-5", createdAt: meeting.startedAt,
            inputTokens: 0, outputTokens: 0, costUSD: 0
        )
        change(&meeting)
        return meeting
    }

    private static func reply(
        project: String = "harbour", tags: String = "Lighthouse, budget", newProject: String = "none"
    ) -> SummaryResult {
        SummaryResult(
            text: "<filing>\nproject: \(project)\ntags: \(tags)\nnew project: \(newProject)\n</filing>", usage: tokens
        )
    }

    private static func result(
        total: Int, tagged: Int, skipped: Int, stopped: String? = nil, cancelled: Bool = false
    ) -> BackfillResult {
        BackfillResult(total: total, tagged: tagged, skipped: skipped, stopped: stopped, cancelled: cancelled)
    }

    // MARK: - Filing

    @Test func aReplyStoresItsTagsAndListedProjectAndMarksTheMeetingAsked() async throws {
        let fixture = try await Fixture([Self.candidate(1)], summarizer: FakeSummarizer(result: Self.reply()))

        #expect(await fixture.run() == Self.result(total: 1, tagged: 1, skipped: 0))

        let filing = try #require(try fixture.stored(1).filing)
        #expect(filing.project == "Harbour")
        #expect(filing.tags == ["lighthouse", "budget"])
        #expect(filing.asked)
        #expect(try !fixture.stored(1).awaitsFiling)
    }

    @Test func anUnlistedProjectIsDroppedAndItsSuggestionStoredOnTheMeeting() async throws {
        let reply = Self.reply(project: "Quarry", tags: "gravel", newProject: "Quarry")
        let fixture = try await Fixture([Self.candidate(1)], summarizer: FakeSummarizer(result: reply))

        #expect(await fixture.run() == Self.result(total: 1, tagged: 1, skipped: 0))

        let filing = try #require(try fixture.stored(1).filing)
        #expect(filing.project == nil)
        #expect(filing.suggestedProject == "Quarry")
        #expect(filing.tags == ["gravel"])
    }

    @Test func aHandClearedProjectStaysClearAndNoProjectListIsSent() async throws {
        let cleared = Self.candidate(1) { meeting in
            var filing = MeetingFiling()
            filing.clearProject()
            meeting.updateFiling(filing)
        }
        let fixture = try await Fixture([cleared], summarizer: FakeSummarizer(result: Self.reply()))

        _ = await fixture.run()

        let call = try #require(fixture.summarizer.calls.first)
        #expect(!call.user.contains("<projects>"))
        #expect(!call.system.contains("project:"))
        let filing = try #require(try fixture.stored(1).filing)
        #expect(filing.project == nil)
        #expect(filing.projectByUser)
        #expect(filing.tags == ["lighthouse", "budget"])
    }

    @Test func removedTagsAreNotReAdded() async throws {
        let removed = Self.candidate(1) { meeting in
            var filing = MeetingFiling()
            filing.addTag("budget")
            filing.removeTag("budget")
            meeting.updateFiling(filing)
        }
        let fixture = try await Fixture([removed], summarizer: FakeSummarizer(result: Self.reply()))

        _ = await fixture.run()

        #expect(try fixture.stored(1).filing?.tags == ["lighthouse"])
    }

    // MARK: - Skips

    @Test func aRefusalIsSkippedUnbilledAndStaysACandidate() async throws {
        let refusal = SummaryResult(text: "", usage: Self.tokens, refusalCategory: "cyber")
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2)], summarizer: FakeSummarizer(result: Self.reply(), queue: [refusal])
        )

        #expect(await fixture.run() == Self.result(total: 2, tagged: 1, skipped: 1))

        #expect(try fixture.stored(1) == Self.candidate(1))
        #expect(fixture.usage.added.count == 1)
        #expect(try fixture.stored(2).filing?.tags == ["lighthouse", "budget"])
    }

    @Test func aReplyWithNoBlockIsSkippedWithItsCostAloneAndStaysACandidate() async throws {
        let blockless = SummaryResult(text: "## Pier\n\nNothing to file.", usage: Self.tokens)
        let fixture = try await Fixture([Self.candidate(1)], summarizer: FakeSummarizer(result: blockless))

        #expect(await fixture.run() == Self.result(total: 1, tagged: 0, skipped: 1))

        let meeting = try fixture.stored(1)
        #expect(meeting.filing == nil)
        #expect(meeting.awaitsFiling)
        #expect(meeting.billing.filingCostUSD == 3)
        #expect(fixture.usage.added.count == 1)
    }

    @Test func aMeetingHeldBeforeItsRequestIsSkippedWithNoRequest() async throws {
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2)], summarizer: FakeSummarizer(result: Self.reply())
        ) { [Self.id(1)] }

        #expect(await fixture.run() == Self.result(total: 2, tagged: 1, skipped: 1))

        #expect(fixture.summarizer.calls.count == 1)
        #expect(fixture.summarizer.calls.first?.user.contains("Pier sync 2") == true)
        #expect(try fixture.stored(1) == Self.candidate(1))
    }

    @Test func aMeetingHeldWhenTheReplyArrivesIsBilledAndItsReplyDropped() async throws {
        let summarizer = FakeSummarizer(result: Self.reply())
        let fixture = try await Fixture([Self.candidate(1)], summarizer: summarizer) {
            summarizer.calls.isEmpty ? [] : [Self.id(1)]
        }

        #expect(await fixture.run() == Self.result(total: 1, tagged: 0, skipped: 1))

        #expect(summarizer.calls.count == 1)
        #expect(fixture.usage.added.count == 1)
        #expect(try fixture.stored(1) == Self.candidate(1))
    }

    @Test func aMeetingFiledDuringTheRunIsSkippedWithNoRequest() async throws {
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2)], summarizer: FakeSummarizer(result: Self.reply())
        )
        let store = fixture.store

        let result = await fixture.run { done, _ in
            guard done == 1 else { return }
            try? await store.amend(Self.id(2)) { meeting in
                var filing = MeetingFiling()
                filing.addTag("gravel")
                meeting.updateFiling(filing)
            }
        }

        #expect(result == Self.result(total: 2, tagged: 1, skipped: 1))
        #expect(fixture.summarizer.calls.count == 1)
        #expect(try fixture.stored(2).filing?.tags == ["gravel"])
    }

    @Test func anAmendFailureSkipsAndCountsThatMeetingAndTheRunGoesOn() async throws {
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2)],
            summarizer: FakeSummarizer(result: Self.reply())
        )
        let folder = fixture.store.directory.appendingPathComponent(Self.id(1).uuidString).path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }

        #expect(await fixture.run() == Self.result(total: 2, tagged: 1, skipped: 1))

        #expect(try fixture.stored(1).awaitsFiling)
        #expect(try fixture.stored(2).filing?.tags == ["lighthouse", "budget"])
    }

    // MARK: - Billing

    @Test func usageIsBilledWithTheSummaryPurposeAndAddedToTheMeetingsFilingCost() async throws {
        let earlier = Self.candidate(1) { $0.billing.filingCostUSD = 0.5 }
        let fixture = try await Fixture([earlier], summarizer: FakeSummarizer(result: Self.reply()))

        _ = await fixture.run()

        #expect(fixture.usage.added == [ProviderUsage(purpose: .summary, inputTokens: 3, outputTokens: 1, costUSD: 3)])
        #expect(try fixture.stored(1).billing.filingCostUSD == 3.5)
    }

    // MARK: - Stop, cancel, resume

    @Test func aThrownErrorStopsTheRunWithItsDescriptionAndLeavesLaterMeetingsAlone() async throws {
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2), Self.candidate(3)],
            summarizer: FakeSummarizer(failure: Overloaded(), queue: [Self.reply()])
        )
        let sink = CapturingLogSink()

        let result = await Log.withSinks(debug: false, sinks: [sink]) { await fixture.run() }

        #expect(result == Self.result(total: 3, tagged: 1, skipped: 0, stopped: "The service is overloaded."))
        #expect(fixture.summarizer.calls.count == 2)
        #expect(try fixture.stored(2) == Self.candidate(2))
        #expect(try fixture.stored(3) == Self.candidate(3))
        #expect(sink.lines.contains("WARNING meeting filing backfill: stopped: The service is overloaded."))
        #expect(sink.lines.contains { $0.contains("filing backfill: 3 total, 1 tagged, 0 skipped, ") && $0.hasSuffix(" ms, stopped") })
    }

    @Test func cancellingBetweenMeetingsStopsBeforeTheNextRequestAndKeepsEarlierTags() async throws {
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2)], summarizer: FakeSummarizer(result: Self.reply())
        )
        let sink = CapturingLogSink()

        let result = await Log.withSinks(debug: false, sinks: [sink]) {
            await Task {
                await fixture.run { _, _ in withUnsafeCurrentTask { $0?.cancel() } }
            }.value
        }

        #expect(result == Self.result(total: 2, tagged: 1, skipped: 0, cancelled: true))
        #expect(fixture.summarizer.calls.count == 1)
        #expect(try fixture.stored(1).filing?.tags == ["lighthouse", "budget"])
        #expect(try fixture.stored(2) == Self.candidate(2))
        #expect(sink.lines.contains { $0.contains("filing backfill: 2 total, 1 tagged, 0 skipped, ") && $0.hasSuffix(" ms, cancelled") })
    }

    /// The task is cancelled just before the request goes out, so the request is in flight.
    @Test func aRequestInFlightWhenCancelledIsAbandonedAndNotBilled() async throws {
        let fixture = try await Fixture([Self.candidate(1)], summarizer: FakeSummarizer(result: Self.reply())) {
            withUnsafeCurrentTask { $0?.cancel() }
            return []
        }

        let result = await Task { await fixture.run() }.value

        #expect(result == Self.result(total: 1, tagged: 0, skipped: 0, cancelled: true))
        #expect(fixture.summarizer.calls.count == 1)
        #expect(fixture.usage.added.isEmpty)
        #expect(try fixture.stored(1) == Self.candidate(1))
    }

    @Test func aSecondRunContinuesWithTheRemainingCandidates() async throws {
        let held = Box<Set<UUID>>([Self.id(2)])
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2), Self.candidate(3)], summarizer: FakeSummarizer(result: Self.reply())
        ) { held.value }

        #expect(await fixture.run() == Self.result(total: 3, tagged: 2, skipped: 1))
        #expect(await fixture.backfill.survey().candidates == [Self.id(2)])

        held.value = []
        #expect(await fixture.run() == Self.result(total: 1, tagged: 1, skipped: 0))
        #expect(fixture.summarizer.calls.last?.user.contains("Pier sync 2") == true)
        #expect(await fixture.backfill.survey().candidates.isEmpty)
    }

    // MARK: - Request, progress, logs

    @Test func theVocabularyIsReadBeforeEachRequestSoTagsWrittenEarlierAreOffered() async throws {
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2)],
            summarizer: FakeSummarizer(queue: [Self.reply(tags: "lighthouse"), Self.reply(tags: "gravel")])
        )

        _ = await fixture.run()

        let calls = fixture.summarizer.calls
        try #require(calls.count == 2)
        #expect(!calls[0].user.contains("<tags>"))
        #expect(calls[1].user.contains("<tags>\nlighthouse\n</tags>"))
        #expect(calls[0].user.contains("<projects>\n- Harbour: the pier rebuild\n- Lantern\n</projects>"))
    }

    @Test func progressReportsDoneOfTotalAfterEveryCandidate() async throws {
        let reported = Box<[[Int]]>([])
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2), Self.candidate(3)], summarizer: FakeSummarizer(result: Self.reply())
        ) { [Self.id(2)] }

        _ = await fixture.run { done, total in reported.value.append([done, total]) }

        #expect(reported.value == [[1, 3], [2, 3], [3, 3]])
    }

    @Test func theLogLinesCarryCountsOnly() async throws {
        let refusal = SummaryResult(text: "", usage: Self.tokens, refusalCategory: "cyber")
        let fixture = try await Fixture(
            [Self.candidate(1), Self.candidate(2)], summarizer: FakeSummarizer(result: Self.reply(), queue: [refusal])
        )
        let sink = CapturingLogSink()

        _ = await Log.withSinks(debug: false, sinks: [sink]) { await fixture.run() }

        let lines = sink.lines.filter { $0.contains("filing backfill") }
        #expect(lines.first == "INFO meeting filing backfill: started, 2 candidates")
        #expect(lines.last?.hasPrefix("INFO meeting filing backfill: 2 total, 1 tagged, 1 skipped, ") == true)
        #expect(lines.last?.hasSuffix(" ms") == true)
        for secret in ["Pier", "lighthouse", "budget", "Harbour", "Lantern", "cyber"] {
            #expect(!sink.lines.contains { $0.contains(secret) })
        }
    }

    // MARK: - Survey

    @Test func theSurveyReadsEveryKeptMeetingAndTheConfigAsTheyAreNow() async throws {
        let filed = Self.candidate(3) { meeting in
            var filing = MeetingFiling()
            filing.adopt(project: nil, tags: ["lighthouse"], suggestion: nil)
            meeting.updateFiling(filing)
        }
        let unsummarised = Self.candidate(4) { $0.summary = nil }
        let meetings = [Self.candidate(1), Self.candidate(2), filed, unsummarised]
        let fixture = try await Fixture(meetings, summarizer: FakeSummarizer())

        let expected = BackfillSurvey(
            meetings: meetings,
            request: { BackfillPrompt.request(for: $0, projects: Self.projects, vocabulary: ["lighthouse"]) },
            overrides: Self.inputOnly
        )
        #expect(await fixture.backfill.survey() == expected)
        #expect(expected.candidates == [Self.id(1), Self.id(2)])
        #expect(expected.unsummarised == 1)
    }
}
