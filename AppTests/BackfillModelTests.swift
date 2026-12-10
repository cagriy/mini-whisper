import Foundation
import MWConfig
import MWMeetingPipeline
import MWStreaming
import Testing
@testable import MiniWhisper

/// Settings › Meetings' Tag older meetings row (design §5 Interfaces › Settings, Control flow ›
/// Tag older meetings; R25–R29).
@MainActor
@Suite(.timeLimit(.minutes(1))) struct BackfillModelTests {
    /// Holds a stubbed run until `open()`.
    @MainActor
    private final class Gate {
        private var isOpen = false
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func wait() async {
            guard !isOpen else { return }
            await withCheckedContinuation { waiters.append($0) }
        }

        func open() {
            isOpen = true
            waiters.forEach { $0.resume() }
            waiters = []
        }
    }

    @MainActor
    private final class Calls {
        var surveys: [BackfillSurvey]
        var surveyed = 0
        var runs = 0
        var changed = 0
        let gate = Gate()

        init(_ surveys: [BackfillSurvey]) { self.surveys = surveys }

        func nextSurvey() -> BackfillSurvey {
            surveyed += 1
            return surveys.count > 1 ? surveys.removeFirst() : surveys[0]
        }
    }

    private static func survey(_ count: Int, unsummarised: Int = 0, estimate: Double = 0.07) -> BackfillSurvey {
        BackfillSurvey(candidates: (0..<count).map { _ in UUID() }, unsummarised: unsummarised, estimateUSD: estimate)
    }

    /// A run that reports `progress`, waits for the gate, and ends with `result`.
    private func model(
        _ surveys: [BackfillSurvey],
        progress: [(Int, Int)] = [],
        result: BackfillResult = BackfillResult(total: 0, tagged: 0, skipped: 0, stopped: nil, cancelled: false),
        hasKey: Bool = true
    ) -> (BackfillModel, Calls) {
        let calls = Calls(surveys)
        let model = BackfillModel(deps: BackfillModel.Dependencies(
            survey: { await calls.nextSurvey() },
            run: { report in
                await MainActor.run { calls.runs += 1 }
                for (done, total) in progress { await report(done, total) }
                await withTaskCancellationHandler {
                    await calls.gate.wait()
                } onCancel: {
                    Task { @MainActor in calls.gate.open() }
                }
                guard Task.isCancelled else { return result }
                return BackfillResult(
                    total: result.total, tagged: result.tagged, skipped: result.skipped, stopped: nil, cancelled: true
                )
            },
            changed: { calls.changed += 1 }
        ))
        model.hasKey = hasKey
        return (model, calls)
    }

    private func settle(_ model: BackfillModel) async {
        await model.running?.value
    }

    // MARK: - The row

    @Test func theRowIsHiddenWithNoCandidatesAndNoResult() async {
        let (model, _) = model([Self.survey(0)])
        #expect(model.isVisible == false)

        await model.refresh()

        #expect(model.isVisible == false)
        #expect(model.showsRow == false)
        #expect(model.status == nil)
    }

    @Test func theDescriptionCountsTheCandidates() async {
        let (model, calls) = model([Self.survey(18)])

        await model.refresh()

        #expect(calls.surveyed == 1)
        #expect(model.isVisible)
        #expect(model.showsRow)
        #expect(model.description == "18 summarised meetings have no project or tags. Each one's summary is read"
            + " once and the meeting is filed.")
        #expect(model.canStart)
        #expect(model.keyLine == nil)
    }

    @Test func oneCandidateReadsInTheSingular() async {
        let (model, _) = model([Self.survey(1)])

        await model.refresh()

        #expect(model.description == "1 summarised meeting has no project or tags. Each one's summary is read once"
            + " and the meeting is filed.")
    }

    @Test func noKeyDisablesThePillAndShowsTheKeyLine() async {
        let (model, _) = model([Self.survey(18)], hasKey: false)
        await model.refresh()

        #expect(model.canStart == false)
        #expect(model.keyLine == "Needs an Anthropic key. Add one in Settings › Keys.")
        model.requestRun()
        #expect(model.confirming == nil)

        model.hasKey = true
        #expect(model.canStart)
        #expect(model.keyLine == nil)
    }

    // MARK: - The confirmation

    @Test func theDialogStatesWhatIsSentAndTheEstimate() async throws {
        let (model, calls) = model([Self.survey(18, unsummarised: 2, estimate: 0.07)])
        await model.refresh()

        model.requestRun()

        let dialog = try #require(model.confirming)
        #expect(dialog.title == "Tag 18 older meetings?")
        #expect(dialog.message == "Each meeting's title and summary, your project names and hints, and the tags in"
            + " use are sent to Anthropic, one request a meeting. Estimated cost: about $0.07.\n\nMeetings are filed"
            + " under your projects as they are now, so add any missing project first. 2 meetings without a summary"
            + " are left out.")
        #expect(dialog.confirmTitle == "Tag Meetings")
        // Nothing is sent before the confirm.
        #expect(calls.runs == 0)
        #expect(model.isRunning == false)
    }

    @Test func theLeftOutSentenceIsDroppedWithNoUnsummarisedMeetings() async throws {
        let (model, _) = model([Self.survey(3, unsummarised: 0, estimate: 0.012)])
        await model.refresh()

        model.requestRun()

        let dialog = try #require(model.confirming)
        #expect(dialog.message.hasSuffix("so add any missing project first."))
        #expect(dialog.message.contains("Estimated cost: about $0.01."))
    }

    @Test func singularCountsInTheDialog() async throws {
        let (model, _) = model([Self.survey(1, unsummarised: 1, estimate: 0.02)])
        await model.refresh()

        model.requestRun()

        let dialog = try #require(model.confirming)
        #expect(dialog.title == "Tag 1 older meeting?")
        #expect(dialog.message.hasSuffix("1 meeting without a summary is left out."))
    }

    @Test(arguments: [0.0, 0.004, 0.0099])
    func anEstimateUnderACentReadsUnderOneCent(estimate: Double) async throws {
        let (model, _) = model([Self.survey(2, estimate: estimate)])
        await model.refresh()

        model.requestRun()

        let dialog = try #require(model.confirming)
        #expect(dialog.message.contains("Estimated cost: under $0.01."))
    }

    @Test func cancellingTheDialogStartsNothing() async {
        let (model, calls) = model([Self.survey(4)])
        await model.refresh()
        model.requestRun()

        model.cancelConfirmation()

        #expect(model.confirming == nil)
        #expect(model.isRunning == false)
        #expect(calls.runs == 0)
    }

    @Test func confirmWithoutTheDialogStartsNothing() async {
        let (model, calls) = model([Self.survey(4)])
        await model.refresh()

        model.confirm()

        #expect(model.isRunning == false)
        #expect(calls.runs == 0)
    }

    // MARK: - Running

    @Test func runningShowsProgressAndDisablesThePill() async {
        let (model, calls) = model(
            [Self.survey(18)], progress: [(7, 18)],
            result: BackfillResult(total: 18, tagged: 18, skipped: 0, stopped: nil, cancelled: false)
        )
        await model.refresh()
        model.requestRun()

        model.confirm()

        #expect(model.confirming == nil)
        #expect(model.isRunning)
        #expect(model.canStart == false)
        #expect(model.status == .progress("Tagging older meetings… 0 of 18"))
        while model.status != .progress("Tagging older meetings… 7 of 18") { await Task.yield() }
        #expect(model.showsRow)
        #expect(model.description.hasPrefix("18 summarised meetings"))
        // A second confirm or a refresh mid-run starts no second run.
        model.requestRun()
        #expect(model.confirming == nil)
        calls.gate.open()
        await settle(model)
        #expect(calls.runs == 1)
    }

    @Test func cancelStopsTheRun() async {
        let (model, calls) = model(
            [Self.survey(5), Self.survey(3)], progress: [(2, 5)],
            result: BackfillResult(total: 5, tagged: 2, skipped: 0, stopped: nil, cancelled: false)
        )
        await model.refresh()
        model.requestRun()
        model.confirm()

        model.cancel()
        await settle(model)

        #expect(model.isRunning == false)
        #expect(model.status == .info("Stopped after 2 of 5. Run this again to continue."))
        #expect(calls.changed == 1)
    }

    // MARK: - Results

    @Test func aStoppedRunGivesItsReason() async {
        let (model, calls) = model(
            [Self.survey(18), Self.survey(11)],
            result: BackfillResult(
                total: 18, tagged: 6, skipped: 1, stopped: "Invalid API key — please update in Settings.",
                cancelled: false
            )
        )
        await model.refresh()
        model.requestRun()
        model.confirm()
        calls.gate.open()
        await settle(model)

        #expect(model.status == .warning(
            "Stopped after 7 of 18: Invalid API key — please update in Settings. Run this again to continue."
        ))
        #expect(model.description.hasPrefix("11 summarised meetings"))
        #expect(model.canStart)
    }

    @Test func aFinishedRunCountsTheTagged() async {
        let (model, calls) = model(
            [Self.survey(18), Self.survey(0)],
            result: BackfillResult(total: 18, tagged: 18, skipped: 0, stopped: nil, cancelled: false)
        )
        await model.refresh()
        model.requestRun()
        model.confirm()
        calls.gate.open()
        await settle(model)

        #expect(model.status == .info("Tagged 18 of 18 meetings."))
    }

    @Test func aFinishedRunCountsTheSkipped() async {
        let (model, calls) = model(
            [Self.survey(18), Self.survey(1)],
            result: BackfillResult(total: 18, tagged: 17, skipped: 1, stopped: nil, cancelled: false)
        )
        await model.refresh()
        model.requestRun()
        model.confirm()
        calls.gate.open()
        await settle(model)

        #expect(model.status == .info("Tagged 17 of 18 meetings. 1 could not be tagged; run this again to retry."))
        #expect(model.showsRow)
    }

    @Test func theEndSurveysAgainAndReportsTheChange() async {
        let (model, calls) = model(
            [Self.survey(4), Self.survey(1)],
            result: BackfillResult(total: 4, tagged: 3, skipped: 1, stopped: nil, cancelled: false)
        )
        await model.refresh()
        model.requestRun()
        model.confirm()
        #expect(calls.changed == 0)
        calls.gate.open()
        await settle(model)

        #expect(calls.surveyed == 2)
        #expect(calls.changed == 1)
        #expect(model.description.hasPrefix("1 summarised meeting has"))
    }

    @Test func theRowGoesWhenNoneRemainAndTheLineStaysUntilTheNextVisit() async {
        let (model, calls) = model(
            [Self.survey(2), Self.survey(0)],
            result: BackfillResult(total: 2, tagged: 2, skipped: 0, stopped: nil, cancelled: false)
        )
        await model.refresh()
        model.requestRun()
        model.confirm()
        calls.gate.open()
        await settle(model)

        #expect(model.showsRow == false)
        #expect(model.isVisible)
        #expect(model.status == .info("Tagged 2 of 2 meetings."))

        await model.refresh()

        #expect(model.status == nil)
        #expect(model.isVisible == false)
    }

    @Test func aRefreshMidRunKeepsTheProgress() async {
        let (model, calls) = model([Self.survey(5), Self.survey(4)], progress: [(1, 5)])
        await model.refresh()
        model.requestRun()
        model.confirm()
        while model.status != .progress("Tagging older meetings… 1 of 5") { await Task.yield() }

        await model.refresh()

        #expect(model.isRunning)
        #expect(model.status == .progress("Tagging older meetings… 1 of 5"))
        calls.gate.open()
        await settle(model)
    }

    // MARK: - Settings

    @Test func settingsKeepsTheKeyPresenceInStep() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mw-backfill-\(UUID().uuidString)", isDirectory: true)
        let secrets = FakeSecrets()
        let settings = SettingsModel(config: .init(), deps: SettingsModel.Dependencies(
            store: .init(directory: directory),
            secrets: secrets,
            hotkeys: FakeHotkeys(),
            sounds: FakeSounds(),
            updates: FakeUpdater(),
            platform: PlatformInfo(osMajor: 14, locale: Locale(identifier: "en_US")),
            assetStatus: { .unavailable },
            installAssets: {},
            prompts: .init(
                directory: directory,
                bundledCleanup: directory.appendingPathComponent("default_prompt.txt"),
                bundledTranscribe: directory.appendingPathComponent("default_transcribe_prompt.txt"),
                bundledSummary: directory.appendingPathComponent("default_summary_prompt.txt")
            ),
            apps: StubApps(),
            pruneHistory: { _ in },
            clearHistory: {},
            openCorrection: { _ in }
        ))
        #expect(settings.backfill.hasKey == false)

        settings.saveKey(.anthropic, value: "sk-ant-test-0000")
        #expect(settings.backfill.hasKey)

        try secrets.removeSecret(for: .anthropic)
        settings.refreshKeys()
        #expect(settings.backfill.hasKey == false)
    }
}
