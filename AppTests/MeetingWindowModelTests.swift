import AppKit
import Foundation
import MWConfig
import MWMeetingPipeline
import MWMeetings
import MWStreaming
import MWTestCall
import MWUsage
import Testing
@testable import MiniWhisper

@MainActor
@Suite struct MeetingWindowModelTests {
    private static let current = PlatformInfo(osMajor: 26, osMinor: 0)
    private static let created = Date(timeIntervalSince1970: 1_794_000_000)
    private static let alex = SpeakerLabel(id: 0, name: "Alex", isUser: true)
    private static let utc = TimeZone(identifier: "UTC")!

    private func chooser(
        keys: Set<KeyAccount> = [.speechmatics],
        engine: MeetingEngine? = nil,
        explained: Bool = false,
        overrides: [String: Double] = [:],
        platform: PlatformInfo = current
    ) -> MeetingWindowModel.Chooser {
        var config = Config()
        config.meetingEngine = engine
        config.meetingSystemAudioExplained = explained
        config.pricingOverrides = overrides
        return MeetingWindowModel.Chooser(
            config: config, platform: platform, accountName: "Alex", hasKey: { keys.contains($0) }
        )
    }

    private func model(_ chooser: MeetingWindowModel.Chooser? = nil, clock: ManualClock = ManualClock()) -> MeetingWindowModel {
        MeetingWindowModel(chooser: chooser ?? self.chooser(), timeZone: Self.utc, clock: clock)
    }

    private func segment(_ speaker: Int, _ start: Double, _ text: String) -> Segment {
        Segment(speaker: speaker, start: start, end: start + 2, text: text, session: 1)
    }

    private func note(_ time: Double, _ text: String) -> Note {
        Note(time: time, text: text, createdAt: Self.created)
    }

    // MARK: - Chooser

    @Test func chooserShowsAboutPricePerHourForTheResolvedEngine() {
        #expect(chooser().priceLabel == "About $0.45 per hour")
        #expect(chooser().engineLine == "Engine: Speechmatics Standard")
        #expect(chooser(keys: [.speechmatics], engine: .speechmaticsEnhanced).priceLabel == "About $0.80 per hour")
        #expect(chooser(keys: [.assemblyai], engine: .speechmaticsEnhanced).priceLabel == "About $0.27 per hour")
        #expect(chooser(overrides: ["speechmatics": 0.01]).priceLabel == "About $0.60 per hour")
    }

    @Test func remoteCardIsDisabledBelow142() {
        let old = chooser(platform: PlatformInfo(osMajor: 14, osMinor: 1))
        #expect(old.remoteUnavailableReason == "needs macOS 14.2")
        #expect(old.canStart(.remote) == false)
        #expect(old.canStart(.inRoom))
        #expect(model(old).mode == .inRoom)

        let supported = chooser(platform: PlatformInfo(osMajor: 14, osMinor: 2))
        #expect(supported.remoteUnavailableReason == nil)
        #expect(model(supported).mode == .remote)
    }

    @Test func startIsDisabledWithoutAnyKey() {
        let none = chooser(keys: [])
        #expect(none.canStart(.remote) == false)
        #expect(none.canStart(.inRoom) == false)
        #expect(none.startBlockedReason == "Add a Speechmatics or AssemblyAI key under Keys.")
        #expect(none.priceLabel == nil)
        #expect(chooser().startBlockedReason == nil)
        #expect(model().canStart)
    }

    @Test func systemAudioNoteShowsOnlyBeforeTheFirstRemoteMeeting() {
        #expect(chooser().showsSystemAudioNote(for: .remote))
        #expect(chooser().showsSystemAudioNote(for: .inRoom) == false)
        #expect(chooser(explained: true).showsSystemAudioNote(for: .remote) == false)
        #expect(chooser(platform: PlatformInfo(osMajor: 14, osMinor: 1)).showsSystemAudioNote(for: .remote) == false)
    }

    @Test func remoteDescriptionNamesTheUser() {
        #expect(chooser().description(of: .remote) == "Microphone plus the audio other apps play (Zoom, Teams, Meet)."
            + " Your microphone is labelled Alex; other voices become Speaker 1, 2…")
        #expect(MeetingWindowModel.title(of: .inRoom) == "In the room")
    }

    // MARK: - Transcript

    @Test func consecutiveSegmentsOfOneSpeakerMergeIntoOneParagraph() {
        let model = model()
        model.apply(.segmentAdded(segment(1, 10, "So the rollout")))
        model.apply(.segmentAdded(segment(1, 13, "slips a week.")))
        model.apply(.segmentAdded(segment(0, 16, "Yes.")))

        let paragraphs = model.rows.compactMap(\.paragraph)
        #expect(paragraphs.map(\.text) == ["So the rollout slips a week.", "Yes."])
        #expect(paragraphs.map(\.speaker) == [1, 0])
    }

    @Test func paragraphHeaderIsNameAndFirstWordTime() throws {
        let model = model()
        model.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Speaker 1")]))
        model.apply(.segmentAdded(segment(1, 2342, "So the Northwind rollout")))
        model.apply(.segmentAdded(segment(1, 2350, "slips a week")))

        let paragraph = try #require(model.rows.first?.paragraph)
        #expect(model.name(of: paragraph.speaker) == "Speaker 1")
        #expect(paragraph.time == "00:39:02")

        model.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Marta")]))
        #expect(model.name(of: 1) == "Marta")
        #expect(model.name(of: 7) == "Speaker 7")
    }

    @Test func appendingASegmentTouchesOnlyTheLastParagraph() {
        let model = model()
        for index in 0..<20_000 {
            model.apply(.segmentAdded(segment(index / 4 % 3, Double(index), "w\(index)")))
        }
        let before = model.rows
        #expect(before.count == 5_000)

        model.apply(.segmentAdded(segment(1, 20_000, "last")))

        let after = model.rows
        #expect(after.count == 5_000)
        #expect(after.dropLast() == before.dropLast())
        #expect(after.last?.paragraph?.text == "w19996 w19997 w19998 w19999 last")
        #expect(model.rebuilds == 0)
    }

    @Test func lateOrRevisedSegmentsRegroupParagraphs() {
        let model = model()
        let middle = segment(1, 12, "b")
        model.apply(.segmentAdded(segment(1, 10, "a")))
        model.apply(.segmentAdded(middle))
        model.apply(.segmentAdded(segment(1, 14, "c")))
        model.apply(.segmentAdded(segment(2, 11, "late")))
        #expect(model.rows.map(\.text) == ["a", "late", "b c"])

        var revised = middle
        revised.speaker = 2
        model.apply(.segmentUpdated(revised))
        #expect(model.rows.map(\.text) == ["a", "late b", "c"])
    }

    @Test func partialRendersAfterTheLastParagraph() {
        let model = model()
        model.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Speaker 1")]))
        model.apply(.segmentAdded(segment(1, 10, "Agreed.")))

        model.apply(.partial("I think the cap", speaker: 0))
        #expect(model.partial == MeetingWindowModel.Partial(text: "I think the cap", header: "Alex"))
        model.apply(.partial("and the demo", speaker: 1))
        #expect(model.partial == MeetingWindowModel.Partial(text: "and the demo", header: nil))
        model.apply(.partial("unattributed", speaker: nil))
        #expect(model.partial?.header == nil)

        model.apply(.segmentAdded(segment(0, 14, "I think the cap should default to 25.")))
        #expect(model.partial == nil)
        #expect(model.rows.count == 2)
        model.apply(.partial("", speaker: 0))
        #expect(model.partial == nil)
    }

    @Test func gapMarkerReadsTranscriptGapConnectionLost() {
        let model = model()
        model.apply(.segmentAdded(segment(1, 2500, "Agreed.")))
        model.apply(.marker(Marker(kind: .gap, start: 2508, end: 2523, reason: "connection lost")))
        model.apply(.marker(Marker(kind: .gap, start: 2600, end: 2610, reason: "input device changed")))

        #expect(model.rows.map(\.text) == [
            "Agreed.",
            "Transcript gap 00:41:48–00:42:03 (connection lost)",
            "Transcript gap 00:43:20–00:43:30 (input device changed)",
        ])
    }

    @Test func pausedMarkersReadPausedAndMacSlept() {
        let model = model()
        model.apply(.marker(Marker(kind: .paused, start: 2650, end: 2650)))
        #expect(model.rows.map(\.text) == ["Paused from 00:44:10"])

        model.apply(.marker(Marker(kind: .paused, start: 2650, end: 2790)))
        #expect(model.rows.map(\.text) == ["Paused 00:44:10–00:46:30"])

        model.apply(.marker(Marker(kind: .sleep, start: 3000, end: 3600)))
        #expect(model.rows.last?.text == "Paused 00:50:00–01:00:00 (Mac slept)")
    }

    @Test func notesAppearInlineAtTheirTimeAndInThePane() {
        let model = model()
        model.apply(.segmentAdded(segment(2, 2380, "I can do the refresh tonight.")))
        model.apply(.segmentAdded(segment(2, 2410, "Wednesday instead.")))
        model.apply(.note(note(2405, "Ask ops for a Wednesday maintenance window")))
        model.apply(.note(note(760, "Marta owns the migration script")))

        #expect(model.rows.map(\.text) == [
            "00:12:40 · Marta owns the migration script",
            "I can do the refresh tonight.",
            "00:40:05 · Ask ops for a Wednesday maintenance window",
            "Wednesday instead.",
        ])
        #expect(model.notes.map(\.time) == [760, 2405])
        #expect(model.notes.first.map(MeetingWindowModel.time(of:)) == "00:12:40")
    }

    @Test func noteTimeIsTheFirstKeystroke() throws {
        let model = model()
        model.apply(.elapsed(2405))
        model.noteDraft = "A"
        model.apply(.elapsed(2410))
        model.noteDraft = "Ask ops\nfor a window "

        let committed = try #require(model.commitNote())
        #expect(committed == MeetingWindowModel.DraftNote(text: "Ask ops\nfor a window", time: 2405))
        #expect(model.noteDraft == "")

        model.noteDraft = "  "
        #expect(model.commitNote() == nil)
        model.noteDraft = ""
        model.apply(.elapsed(2420))
        model.noteDraft = "Next"
        #expect(model.commitNote()?.time == 2420)
    }

    // MARK: - Header

    @Test func connectionChipReadsReconnectingWithAttempt() {
        let model = model()
        #expect(model.connectionChip == nil)
        model.apply(.connection(.reconnecting(attempt: 2)))
        #expect(model.connectionChip == "Reconnecting (2)")
        model.apply(.connection(.connected))
        #expect(model.connectionChip == nil)
        model.apply(.connection(.reconnecting(attempt: 1)))
        model.apply(.state(.paused(.user)))
        #expect(model.connectionChip == nil)
    }

    @Test func captureChipReadsSystemAudioOff() {
        let remote = model()
        #expect(remote.captureChip == "Mic")
        remote.apply(.systemAudio(.on))
        #expect(remote.captureChip == "Mic · System audio")
        remote.apply(.systemAudio(.unavailable("needs macOS 14.2")))
        #expect(remote.captureChip == "System audio off")

        let inRoom = model()
        inRoom.mode = .inRoom
        #expect(inRoom.captureChip == "Mic")
    }

    @Test func elapsedAndCostFormat() {
        let model = model()
        #expect(model.elapsedText == "00:00:00")
        #expect(model.costText == "$0.00")
        model.apply(.elapsed(2537))
        model.apply(.cost(0.3166))
        #expect(model.elapsedText == "00:42:17")
        #expect(model.costText == "$0.32")
    }

    @Test func headerShowsTheMeetingTitleModeAndEngine() {
        let model = model()
        model.show(Meeting(
            title: "Zoom · 9 Nov 2026 14:30", startedAt: Self.created, mode: .remote,
            engine: .speechmaticsStandard, userName: "Alex"
        ))
        #expect(model.title == "Zoom · 9 Nov 2026 14:30")
        #expect(MeetingWindowModel.title(of: model.mode) == "Remote call")
        #expect(model.sourceLine == "Speechmatics Standard · English")
        #expect(model.pauseTitle == "Pause")
        model.apply(.state(.paused(.sleep)))
        #expect(model.pauseTitle == "Resume")
    }

    @Test func silenceHintTextAndPaneURL() {
        let model = model()
        #expect(model.silenceHint == nil)
        model.apply(.systemAudio(.silentHint))
        #expect(model.silenceHint == "No audio from other apps yet. Check System Settings → Privacy & Security"
            + " → Screen & System Audio Recording.")
        #expect(MeetingWindowModel.privacySettingsURL.absoluteString
            == "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")
    }

    @Test func renameToAnExistingNameAsksToMerge() {
        let model = model()
        model.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Marta"), SpeakerLabel(id: 3, name: "Speaker 3")]))

        #expect(model.renameTitle(of: 3) == "Rename Speaker 3 (every segment)")
        #expect(model.mergePrompt(renaming: 3, to: " Marta ") == "Merge Speaker 3 into Marta?")
        #expect(model.mergePrompt(renaming: 3, to: "Priya") == nil)
        #expect(model.mergePrompt(renaming: 1, to: "Marta") == nil)
    }

    // MARK: - Stopped

    private static let startedAt = Date(timeIntervalSince1970: 1_794_234_600)
    private static let summary = Summary(
        text: """
        ## Summary
        The Northwind rollout stays on schedule.

        ## Decisions
        - Sign-off moves to Wednesday (**Priya**).

        ## Action items
        - **Priya**: refresh staging data tonight.
        - **Marta**: migration script by Wednesday.

        ## Open questions
        - Whether the cap applies to trial accounts.
        """,
        model: "claude-sonnet-5-5",
        createdAt: Date(timeIntervalSince1970: 1_794_237_580),
        inputTokens: 12_480,
        outputTokens: 610,
        costUSD: 0.03106
    )

    private static func meeting(title: String = "Zoom · 9 Nov 2026 14:30", ended: Bool = false) -> Meeting {
        Meeting(
            title: title, startedAt: startedAt,
            endedAt: ended ? Date(timeIntervalSince1970: 1_794_237_560) : nil,
            durationSeconds: ended ? 2932 : 0, mode: .remote, engine: .speechmaticsStandard, userName: "Alex",
            billing: Billing(engineSeconds: 2932, costUSD: ended ? 0.3665 : 0)
        )
    }

    /// A stopped meeting with one segment unless `transcribed` is false.
    private func stopped(
        _ summary: SummaryState?, transcribed: Bool = true, clock: ManualClock = ManualClock()
    ) -> MeetingWindowModel {
        let model = model(clock: clock)
        model.show(Self.meeting())
        if transcribed { model.apply(.segmentAdded(segment(1, 10, "Agreed."))) }
        model.apply(.state(.stopped))
        if let summary { model.apply(.summary(summary)) }
        return model
    }

    @Test func noKeyPanelReadsAddAnAnthropicKey() {
        let model = stopped(.none("No summary: add an Anthropic key under Keys."))
        #expect(model.summaryPanel == .message("No summary: add an Anthropic key under Keys.", canSummarise: true))
    }

    @Test func failedPanelShowsTheReasonAndSummarise() {
        let model = stopped(.failed("HTTP 529"))
        #expect(model.summaryPanel == .message("HTTP 529", canSummarise: true))
        #expect(model.canSummarise)
    }

    @Test func declinedPanelReadsSummaryDeclinedCategory() {
        let model = stopped(.failed("Summary declined (cyber)"))
        #expect(model.summaryPanel == .message("Summary declined (cyber)", canSummarise: true))
    }

    @Test func emptyPanelReadsNothingWasTranscribed() {
        let declined = stopped(.none("Nothing was transcribed."), transcribed: false)
        #expect(declined.summaryPanel == .message("Nothing was transcribed.", canSummarise: false))
        // An empty meeting opened from the list has no summary event at all.
        #expect(stopped(nil, transcribed: false).summaryPanel == .message("Nothing was transcribed.", canSummarise: false))
    }

    private static let meta = "Claude Sonnet 5.5 · 15:19 · 12.5k in / 610 out tokens · $0.03"

    @Test func summaryPanelForEachOfTheSixStates() {
        let blocks = SummaryDocument(markdown: Self.summary.text).blocks
        #expect(stopped(.none("No summary: add an Anthropic key under Keys.")).summaryPanel
            == .message("No summary: add an Anthropic key under Keys.", canSummarise: true))
        #expect(stopped(.writing).summaryPanel == .writing)
        #expect(stopped(.ready(Self.summary)).summaryPanel == .ready(blocks: blocks, meta: Self.meta, notice: nil))
        #expect(stopped(.failed("HTTP 529")).summaryPanel == .message("HTTP 529", canSummarise: true))

        let rewriting = stopped(.ready(Self.summary))
        rewriting.apply(.summary(.rewriting(Self.summary)))
        #expect(rewriting.summaryPanel == .ready(blocks: blocks, meta: Self.meta, notice: .rewriting))
        #expect(rewriting.canSummarise == false)

        let kept = stopped(.ready(Self.summary))
        kept.apply(.summary(.rewriting(Self.summary)))
        kept.apply(.summary(.kept(Self.summary, reason: "API error (503).")))
        #expect(kept.summaryPanel == .ready(blocks: blocks, meta: Self.meta, notice: .failed("API error (503).")))
        #expect(kept.canSummarise == false)
    }

    @Test func fourSectionSummaryRendersAsHeadedBlocks() {
        #expect(stopped(.ready(Self.summary)).summaryPanel == .ready(blocks: [
            .heading(level: 2, text: "Summary"),
            .paragraph("The Northwind rollout stays on schedule."),
            .heading(level: 2, text: "Decisions"),
            .item(depth: 0, ordinal: nil, text: "Sign-off moves to Wednesday (**Priya**)."),
            .heading(level: 2, text: "Action items"),
            .item(depth: 0, ordinal: nil, text: "**Priya**: refresh staging data tonight."),
            .item(depth: 0, ordinal: nil, text: "**Marta**: migration script by Wednesday."),
            .heading(level: 2, text: "Open questions"),
            .item(depth: 0, ordinal: nil, text: "Whether the cap applies to trial accounts."),
        ], meta: Self.meta, notice: nil))
    }

    @Test func partialMarkStaysInTheMeta() {
        let long = model()
        long.show(Self.meeting())
        long.apply(.segmentAdded(segment(1, 0, String(repeating: "a", count: 600_000))))
        long.apply(.state(.stopped))
        let partial = Self.meta + " · partial"

        long.apply(.summary(.ready(Self.summary)))
        #expect(Self.meta(of: long.summaryPanel) == partial)
        long.apply(.summary(.rewriting(Self.summary)))
        #expect(Self.meta(of: long.summaryPanel) == partial)
        long.apply(.summary(.kept(Self.summary, reason: "API error (503).")))
        #expect(Self.meta(of: long.summaryPanel) == partial)
        #expect(Self.meta(of: stopped(.ready(Self.summary)).summaryPanel) == Self.meta)
    }

    private static func meta(of panel: MeetingWindowModel.SummaryPanel?) -> String? {
        if case .ready(_, let meta, _)? = panel { meta } else { nil }
    }

    @Test func summariseButtonExistsOnlyWithoutASummary() {
        let model = model()
        model.show(Self.meeting())
        model.apply(.segmentAdded(segment(1, 10, "Agreed.")))
        model.apply(.state(.recording))
        #expect(model.summaryPanel == nil)
        #expect(model.canSummarise == false)

        model.apply(.state(.stopped))
        #expect(model.summaryPanel == .message("No summary yet.", canSummarise: true))
        model.apply(.summary(.writing))
        #expect(model.summaryPanel == .writing)
        #expect(model.canSummarise == false)
        model.apply(.summary(.ready(Self.summary)))
        #expect(model.canSummarise == false)
    }

    @Test func editAndReassignAreOfferedOnlyWhenStopped() throws {
        let model = model()
        let first = segment(1, 10, "So the rollout")
        let second = segment(1, 13, "slips a week.")
        model.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Marta")]))
        model.apply(.segmentAdded(first))
        model.apply(.segmentAdded(second))
        model.apply(.state(.recording))
        let drafts = [
            MeetingWindowModel.SegmentEdit(segment: first.id, text: " So the Northwind rollout "),
            MeetingWindowModel.SegmentEdit(segment: second.id, text: "slips a week."),
        ]
        #expect(model.canEdit == false)
        #expect(model.edits(drafts).isEmpty)
        #expect(model.reassignChoices(for: first.id).isEmpty)

        model.apply(.state(.stopped))
        let paragraph = try #require(model.rows.first?.paragraph)
        #expect(model.canEdit)
        #expect(model.segments(in: paragraph).map(\.text) == ["So the rollout", "slips a week."])
        #expect(model.edits(drafts) == [.init(segment: first.id, text: "So the Northwind rollout")])
        #expect(model.edits([.init(segment: second.id, text: "  ")]).isEmpty)
        #expect(model.reassignChoices(for: first.id).count == 2)
    }

    @Test func reassignMenuListsEverySpeaker() {
        let model = model()
        let marta = segment(1, 10, "Agreed.")
        model.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Marta"), SpeakerLabel(id: 2, name: "Priya")]))
        model.apply(.segmentAdded(marta))
        model.apply(.state(.stopped))

        #expect(model.reassignChoices(for: marta.id) == [
            .init(id: 0, name: "Alex", isCurrent: false),
            .init(id: 1, name: "Marta", isCurrent: true),
            .init(id: 2, name: "Priya", isCurrent: false),
        ])
        #expect(model.reassignChoices(for: UUID()).isEmpty)
    }

    @Test func titleEditCallsRetitle() {
        let model = model()
        model.show(Self.meeting())

        #expect(model.commitTitle("  Northwind rollout sync ") == "Northwind rollout sync")
        #expect(model.title == "Northwind rollout sync")
        #expect(model.commitTitle("Northwind rollout sync") == nil)
        #expect(model.commitTitle("   ") == nil)
        #expect(model.title == "Northwind rollout sync")
    }

    @Test func aSummarysTitleReplacesTheHeaderTitle() {
        let model = model()
        model.show(Self.meeting())

        model.apply(.title("API Platform Options · 9 Nov 2026 14:30"))

        #expect(model.title == "API Platform Options · 9 Nov 2026 14:30")
        #expect(model.commitTitle("API Platform Options · 9 Nov 2026 14:30") == nil)
    }

    @Test func stoppedHeaderShowsDurationTotalAndEndTime() {
        let model = model()
        model.show(Self.meeting())
        model.apply(.elapsed(2930))
        model.apply(.cost(0.36))
        #expect(model.endedChip == nil)

        model.apply(.state(.stopped))
        model.show(Self.meeting(ended: true))
        #expect(model.elapsedText == "00:48:52")
        #expect(model.endedChip == "Ended 15:19")
        #expect(model.costText == "$0.37")
        model.apply(.summary(.ready(Self.summary)))
        #expect(model.costText == "$0.40")
    }

    // MARK: - Regenerate

    private static let regenerated = Summary(
        text: "## Rollout\n- On schedule.", model: "claude-sonnet-5-5",
        createdAt: Date(timeIntervalSince1970: 1_794_240_000), inputTokens: 13_000, outputTokens: 480, costUSD: 0.05
    )

    @Test func costAfterARegenerateIncludesTheReplacedSummary() {
        let model = stopped(.ready(Self.summary))
        model.show(Self.meeting(ended: true))

        model.apply(.summary(.rewriting(Self.summary)))
        #expect(model.costText == Pricing.dollars(0.3665 + 0.03106))
        model.apply(.summary(.ready(Self.regenerated)))
        #expect(model.costText == Pricing.dollars(0.3665 + 0.03106 + 0.05))
        #expect(model.costText == "$0.45")

        // Nothing is replaced when the summary is kept.
        model.apply(.summary(.rewriting(Self.regenerated)))
        model.apply(.summary(.kept(Self.regenerated, reason: "API error (503).")))
        #expect(model.costText == "$0.45")
    }

    @Test func showReadsTheReplacedCostFromBilling() {
        var meeting = Self.meeting(ended: true)
        meeting.billing.replacedSummaryCostUSD = 0.03106
        let model = stopped(.ready(Self.regenerated))

        model.show(meeting)

        #expect(model.costText == Pricing.dollars(0.3665 + 0.03106 + 0.05))
    }

    @Test func copyAndRegenerateAvailability() {
        let live = model()
        live.apply(.state(.recording))
        #expect(live.canCopySummary == false)
        #expect(live.canRegenerate == false)

        let cases: [(SummaryState?, copy: Bool, regenerate: Bool)] = [
            (nil, false, false),
            (.none("No summary: add an Anthropic key under Keys."), false, false),
            (.failed("HTTP 529"), false, false),
            (.writing, false, false),
            (.ready(Self.summary), true, true),
            (.rewriting(Self.summary), true, false),
            (.kept(Self.summary, reason: "API error (503)."), true, true),
        ]
        for (state, copy, regenerate) in cases {
            let model = stopped(state)
            #expect(model.canCopySummary == copy, "\(String(describing: state))")
            #expect(model.canRegenerate == regenerate, "\(String(describing: state))")
        }
    }

    @Test func regeneratePromptNamesTheCurrentCost() {
        let model = stopped(.ready(Self.summary))
        #expect(model.regeneratePrompt
            == "The current summary cost $0.03. It stays until the new one arrives, and stays if the request fails.")
        model.apply(.summary(.rewriting(Self.summary)))
        #expect(model.regeneratePrompt == nil)
        model.apply(.summary(.ready(Self.regenerated)))
        #expect(model.regeneratePrompt
            == "The current summary cost $0.05. It stays until the new one arrives, and stays if the request fails.")
        #expect(stopped(nil).regeneratePrompt == nil)
    }

    // MARK: - Finished page

    private static let topics = Summary(
        text: """
        ## Catalog entries
        - Existing entries were reviewed in the shared sheet
          - Harbour billing
        ## Next Steps
        1. **Tomas** adds the two projects by Friday
        2. See [the index](https://example.com/index)

        """,
        model: "claude-sonnet-5-5",
        createdAt: Date(timeIntervalSince1970: 1_794_237_580),
        inputTokens: 12_480,
        outputTokens: 610,
        costUSD: 0.03106
    )

    @Test func copyPayloadCarriesTitleAndSummaryInThreeForms() throws {
        let model = stopped(.ready(Self.topics))
        let payload = try #require(model.copyPayload)
        let document = SummaryDocument(markdown: Self.topics.text)

        #expect(payload.markdown == SummaryDocument.markdown(title: "Zoom · 9 Nov 2026 14:30", summary: Self.topics.text))
        #expect(payload.markdown.hasPrefix("# Zoom · 9 Nov 2026 14:30\n\n## Catalog entries\n"))
        #expect(payload.html == document.html(title: "Zoom · 9 Nov 2026 14:30"))
        let rtf = try NSAttributedString(
            data: payload.rtf, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil
        )
        #expect(rtf.string == SummaryRichText.attributed(title: "Zoom · 9 Nov 2026 14:30", blocks: document.blocks).string)
        #expect(rtf.string.hasPrefix("Zoom · 9 Nov 2026 14:30\nCatalog entries\n"))

        _ = model.commitTitle("Catalog review")
        #expect(model.copyPayload?.markdown.hasPrefix("# Catalog review\n\n") == true)
        #expect(stopped(nil).copyPayload == nil)
        #expect(stopped(.writing).copyPayload == nil)
    }

    @Test func justCopiedClearsAfter1point5Seconds() async throws {
        let clock = ManualClock()
        let model = stopped(.ready(Self.summary), clock: clock)
        var sleeps = clock.sleeps.makeAsyncIterator()
        #expect(model.justCopied == false)

        model.didCopySummary()

        #expect(model.justCopied)
        // Without a reset under way the clock is never asked to sleep, and the wait below would not end.
        try #require(model.copyReset != nil)
        #expect(await sleeps.next() == .milliseconds(1500))
        #expect(model.justCopied)
        clock.wake()
        await model.copyReset?.value
        #expect(model.justCopied == false)
    }

    @Test func opensOnSummaryOrOnTranscriptForATestCall() {
        let meeting = model()
        meeting.show(Self.meeting())
        meeting.selectedTab = .notes
        meeting.apply(.state(.stopped))
        #expect(meeting.selectedTab == .summary)

        let test = model()
        test.show(Self.testMeeting())
        test.apply(.state(.stopped))
        #expect(test.selectedTab == .transcript)
    }

    @Test func tabIsSetOnlyWhenTheMeetingFirstStops() {
        let model = model()
        model.show(Self.meeting())
        model.apply(.state(.recording))
        model.apply(.state(.stopped))
        model.selectedTab = .notes

        model.apply(.state(.stopped))
        model.apply(.summary(.writing))
        model.apply(.summary(.ready(Self.summary)))

        #expect(model.selectedTab == .notes)
    }

    @Test func notesTabCountsOnlyAboveZero() {
        let model = model()
        #expect(model.notesTabTitle == "Notes")
        model.apply(.note(note(760, "Marta owns the migration script")))
        model.apply(.note(note(2405, "Ask ops for a window")))
        #expect(model.notesTabTitle == "Notes · 2")
    }

    @Test func chipsReadDateRangeDurationModeSpeakersAndCost() {
        let model = model()
        model.show(Self.meeting())
        model.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Marta"), SpeakerLabel(id: 2, name: "Priya")]))
        #expect(model.chips.isEmpty)

        model.apply(.state(.stopped))
        model.show(Self.meeting(ended: true))
        #expect(model.chips.map(\.text) == [
            "Mon 9 Nov · 14:30–15:19", "48 min", "Remote call", "Alex, Marta, Priya", "$0.37 total",
        ])

        model.apply(.speakers([
            Self.alex, SpeakerLabel(id: 1, name: "Marta"), SpeakerLabel(id: 2, name: "Priya"),
            SpeakerLabel(id: 3, name: "Speaker 3"), SpeakerLabel(id: 4, name: "Speaker 4"),
        ]))
        model.apply(.summary(.ready(Self.summary)))
        #expect(model.chips.map(\.text) == [
            "Mon 9 Nov · 14:30–15:19", "48 min", "Remote call", "Alex, Marta, Priya +2", "$0.40 total",
        ])

        model.apply(.speakers([]))
        #expect(model.chips.map(\.text) == ["Mon 9 Nov · 14:30–15:19", "48 min", "Remote call", "$0.40 total"])
    }

    @Test func silenceStopChipFollowsTheDuration() {
        for (seconds, text) in [(60, "Stopped after 1 min without speech"), (300, "Stopped after 5 min without speech")] {
            let model = model()
            model.apply(.state(.stopped))
            var meeting = Self.meeting(ended: true)
            meeting.silenceStopSeconds = seconds
            model.show(meeting)

            #expect(model.chips[1].text == "48 min")
            #expect(model.chips[2] == HeaderChip(text: text, kind: .flag, symbol: "pause.circle"))
        }
    }

    @Test func noSilenceStopChipWithoutTheField() {
        let model = model()
        model.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Marta"), SpeakerLabel(id: 2, name: "Priya")]))
        model.apply(.state(.stopped))
        model.show(Self.meeting(ended: true))

        #expect(model.chips == [
            "Mon 9 Nov · 14:30–15:19", "48 min", "Remote call", "Alex, Marta, Priya", "$0.37 total",
        ].map { HeaderChip(text: $0, kind: .plain, symbol: nil) })
    }

    @Test func pillTextIsMinutesSecondsUnderAnHourThenHours() {
        let model = model()
        model.show(Self.meeting())
        model.apply(.state(.recording))
        #expect(model.pillTitle == "Zoom · 9 Nov 2026 14:30")
        #expect(model.pillDetail == "00:00")
        for (seconds, text) in [(768.4, "12:48"), (3599, "59:59"), (3600, "1:00:00"), (4380, "1:13:00"), (36_061, "10:01:01")] {
            model.apply(.elapsed(seconds))
            #expect(model.pillDetail == text)
        }
    }

    @Test func pillReadsPausedAndStarting() {
        let model = model()
        model.apply(.state(.starting))
        #expect(model.pillTitle == "Starting…")
        model.show(Self.meeting())
        model.apply(.state(.recording))
        model.apply(.elapsed(768))
        model.apply(.state(.paused(.user)))
        #expect(model.pillDetail == "Paused")
        model.apply(.state(.paused(.sleep)))
        #expect(model.pillDetail == "Paused")
        model.apply(.state(.recording))
        #expect(model.pillDetail == "12:48")
    }

    @Test func sourceLineInvitesEditingOnlyOutsideATestCall() {
        let model = model()
        model.show(Self.meeting())
        model.apply(.state(.recording))
        #expect(model.sourceLine == "Speechmatics Standard · English")
        model.apply(.state(.stopped))
        #expect(model.sourceLine == "Speechmatics Standard · English · double-click a paragraph to edit it,"
            + " click a name to rename the speaker")

        let test = self.model()
        test.show(Self.testMeeting())
        test.apply(.state(.stopped))
        #expect(test.sourceLine == "AssemblyAI Universal-Streaming · English · speaker names stay as the engine"
            + " labelled them")
    }

    // MARK: - Test calls

    private static let tag = TestCallTag(scenarioID: "sprint-planning", revision: 1, scenarioTitle: "Sprint planning")

    private static func testMeeting() -> Meeting {
        Meeting(
            title: "Test call · Sprint planning", startedAt: startedAt, mode: .remote, engine: .assemblyaiStreaming,
            userName: "Alex", test: tag
        )
    }

    @Test func testMeetingCannotPauseAndSaysWhy() {
        let model = model()
        model.show(Self.testMeeting())
        model.apply(.state(.recording))

        #expect(model.isTest)
        #expect(model.canPause == false)
        #expect(model.canStop)
        #expect(model.pauseHelp == "Not available in a test call")

        model.apply(.state(.paused(.sleep)))
        #expect(model.canPause == false)
        #expect(model.canStop)
    }

    @Test func testSourceLineCarriesTheLabellingNote() {
        let model = model()
        model.show(Self.testMeeting())
        model.apply(.state(.recording))
        #expect(model.sourceLine == "AssemblyAI Universal-Streaming · English · speaker names stay as the engine"
            + " labels them; the score checks them")

        model.apply(.state(.stopped))
        #expect(model.sourceLine == "AssemblyAI Universal-Streaming · English · speaker names stay as the engine"
            + " labelled them")
    }

    @Test func ordinaryMeetingsUnchanged() {
        let model = model()
        #expect(model.canPause == false)
        #expect(model.canStop == false)

        model.show(Self.meeting())
        model.apply(.state(.recording))

        #expect(model.isTest == false)
        #expect(model.testCall == nil)
        #expect(model.canPause)
        #expect(model.canStop)
        #expect(model.pauseHelp == nil)
        #expect(model.sourceLine == "Speechmatics Standard · English")
        model.apply(.state(.paused(.user)))
        #expect(model.canPause)
        model.apply(.state(.stopped))
        #expect(model.canPause == false)
        #expect(model.canStop == false)
        #expect(model.sourceLine?.hasPrefix("Speechmatics Standard · English · double-click") == true)
    }

    @Test func testMeetingShowsItsScenariosScriptUntilTheSessionsPaneArrives() throws {
        let model = model()
        model.show(Self.testMeeting())
        let shown = try #require(model.testCall)
        #expect(shown.title == "Script · Sprint planning")

        let session = TestCallPaneModel(scenario: shown.scenario, casting: [:])
        model.attach(session)
        model.show(Self.testMeeting())

        #expect(model.testCall === session)
    }

    @Test func testScoreEventIsKept() {
        let model = model()
        #expect(model.testScore == nil)

        model.apply(.testScore(.missing))
        #expect(model.testScore == .missing)
        model.apply(.testScore(.unreadable))
        #expect(model.testScore == .unreadable)
    }

    // MARK: - Remembered voices

    private static let bob = NameMatch(key: "1:B", name: "Bob", person: UUID(), state: .suggested, score: 0.62)
    private static let alice = NameMatch(key: "1:C", name: "Alice", person: UUID(), state: .applied, score: 0.81)

    /// Speaker 2 ("1:B", "1:D") is offered Bob for "1:B"; Alice ("1:C") was applied; Speaker 4
    /// ("1:E") has no match. One paragraph each, in that order, the last two of Speaker 2's
    /// second key; `routeOn` is the meeting's route switch.
    private func voiced(routeOn: Bool = true, meeting: Meeting = meeting()) -> MeetingWindowModel {
        let model = MeetingWindowModel(
            chooser: chooser(), timeZone: Self.utc, clock: ManualClock(),
            voiceRouteEnabled: { $0 == meeting.engine && routeOn }
        )
        model.show(meeting)
        model.apply(.speakers([
            Self.alex,
            SpeakerLabel(id: 2, name: "Speaker 2", providerKeys: ["1:B", "1:D"], matches: [Self.bob]),
            SpeakerLabel(id: 3, name: "Alice", providerKeys: ["1:C"], matches: [Self.alice]),
            SpeakerLabel(id: 4, name: "Speaker 4", providerKeys: ["1:E"]),
        ]))
        for (index, (speaker, label)) in [(2, "B"), (3, "C"), (4, "E"), (2, "D")].enumerated() {
            model.apply(.segmentAdded(Segment(
                speaker: speaker, start: Double(index * 10), end: Double(index * 10 + 2), text: "Line \(index).",
                session: 1, providerLabel: label
            )))
        }
        return model
    }

    private func paragraphs(_ model: MeetingWindowModel) -> [MeetingWindowModel.Paragraph] {
        model.rows.compactMap(\.paragraph)
    }

    @Test func aSuggestedMatchShowsAsSuggested() throws {
        let model = voiced()
        let paragraph = try #require(paragraphs(model).first)

        #expect(model.nameState(of: paragraph) == .suggested(Self.bob))
        #expect(model.name(of: paragraph.speaker) == "Speaker 2")
    }

    @Test func anAppliedMatchShowsAsApplied() {
        let model = voiced()
        #expect(model.nameState(of: paragraphs(model)[1]) == .applied(Self.alice))
    }

    @Test func aParagraphWithoutAMatchIsPlain() {
        let model = voiced()
        let rows = paragraphs(model)

        #expect(model.nameState(of: rows[2]) == .plain)
        // Speaker 2's other key holds no match.
        #expect(model.nameState(of: rows[3]) == .plain)
    }

    @Test func aTestCallIsAlwaysPlain() {
        let model = voiced(meeting: Self.testMeeting())
        model.apply(.state(.recording))
        model.apply(.voiceData(active: true, keys: ["1:B"]))

        #expect(paragraphs(model).map(model.nameState(of:)) == [.plain, .plain, .plain, .plain])
        #expect(model.learnsVoice(speaker: 2) == false)
    }

    @Test func learnsVoiceWhileLiveWithTheRouteOn() {
        let model = voiced()
        model.apply(.state(.recording))
        #expect(model.learnsVoice(speaker: 2) == false)

        model.apply(.voiceData(active: true, keys: []))
        #expect(model.learnsVoice(speaker: 2))
        #expect(model.learnsVoice(speaker: 4))

        model.apply(.state(.paused(.user)))
        #expect(model.learnsVoice(speaker: 4))

        // The voice model failed to load: the route is off for this meeting.
        model.apply(.voiceData(active: false, keys: []))
        #expect(model.learnsVoice(speaker: 4) == false)
    }

    @Test func afterStopLearnsVoiceOnlyForKeysWithVoiceData() {
        let model = voiced()
        model.apply(.state(.recording))
        model.apply(.voiceData(active: true, keys: []))
        model.apply(.state(.stopped))
        model.apply(.voiceData(active: true, keys: ["1:D", MeetingVoices.userKey]))

        #expect(model.learnsVoice(speaker: 2))
        #expect(model.learnsVoice(speaker: 3) == false)
        #expect(model.learnsVoice(speaker: 4) == false)
        // The user's microphone voice is kept under its own key.
        #expect(model.learnsVoice(speaker: 0))
    }

    @Test func neverLearnsWithTheRouteOff() {
        let live = voiced(routeOn: false)
        live.apply(.state(.recording))
        live.apply(.voiceData(active: true, keys: []))
        #expect(live.learnsVoice(speaker: 2) == false)

        let stored = voiced(routeOn: false)
        stored.apply(.voiceData(active: false, keys: ["1:B"]))
        stored.apply(.state(.stopped))
        #expect(stored.learnsVoice(speaker: 2) == false)
    }

    @Test func theRememberedLineNamesTheTrimmedDraft() {
        let model = voiced()
        model.apply(.state(.recording))
        model.apply(.voiceData(active: true, keys: []))

        #expect(model.rememberLine(speaker: 4, draft: " Carol ") == "This voice will be remembered as Carol.")
        // A blank or default name creates no one (R17).
        #expect(model.rememberLine(speaker: 4, draft: "  ") == nil)
        #expect(model.rememberLine(speaker: 4, draft: "Speaker 7") == nil)

        model.apply(.voiceData(active: false, keys: []))
        #expect(model.rememberLine(speaker: 4, draft: "Carol") == nil)
    }

    @Test func theNoticeIsKeptForTheLiveHeader() {
        let model = voiced()
        #expect(model.notice == nil)

        model.apply(.notice("Speechmatics ignored some remembered voices. Rename those speakers to learn them again."))

        #expect(model.notice?.text
            == "Speechmatics ignored some remembered voices. Rename those speakers to learn them again.")
        #expect(model.notice?.opensMeetingSettings == false)
    }

    @Test func editOfASuggestionTitlesThePopoverNameSpeakerN() {
        let model = voiced()
        let rows = paragraphs(model)

        #expect(model.renameTitle(of: rows[0]) == "Name Speaker 2 (every segment)")
        #expect(model.renameDraft(of: rows[0]) == "Bob")
        #expect(model.renameTitle(of: rows[2]) == "Rename Speaker 4 (every segment)")
        #expect(model.renameDraft(of: rows[2]) == "Speaker 4")
        #expect(model.renameTitle(of: rows[1]) == "Rename Alice (every segment)")
    }

    @Test func theRejectLabelIsNotName() {
        let model = voiced()
        model.apply(.speakers([
            Self.alex,
            SpeakerLabel(id: 2, name: "Bob", providerKeys: ["1:B", "1:D"], matches: [
                NameMatch(key: "1:B", name: "Bob", person: Self.bob.person, state: .applied, score: 0.74),
            ]),
        ]))

        #expect(model.rejectTitle(of: paragraphs(model)[0]) == "Not Bob")
    }

    // MARK: - Names from the conversation

    private static let saidByDan = UUID()

    /// Suggested for Speaker 1's first key from what Dan said at 04:40.
    private static func kate(
        _ state: NameMatch.State = .suggested, name: String = "Kate", evidence segment: UUID = saidByDan
    ) -> NameMatch {
        NameMatch(
            key: "1:A", name: name, person: nil, source: "conversation", state: state,
            evidence: NameEvidence(segment: segment, time: 280, text: "Thanks \(name) for setting this up"),
            kind: "addressed"
        )
    }

    /// Speaker 1 ("1:A", "1:F") holds `match`. Paragraphs: Speaker 1 on "1:A", Dan saying the
    /// evidence, then Speaker 1 on "1:F".
    private func conversed(_ match: NameMatch = kate(), meeting: Meeting = meeting()) -> MeetingWindowModel {
        let model = model()
        model.show(meeting)
        model.apply(.speakers([
            Self.alex,
            SpeakerLabel(id: 1, name: "Speaker 1", providerKeys: ["1:A", "1:F"], matches: [match]),
            SpeakerLabel(id: 2, name: "Dan", providerKeys: ["1:B"]),
        ]))
        let lines = [(UUID(), 1, 250.0, "A"), (Self.saidByDan, 2, 280, "B"), (UUID(), 1, 300, "F")]
        for (id, speaker, start, label) in lines {
            model.apply(.segmentAdded(Segment(
                id: id, speaker: speaker, start: start, end: start + 4, text: "Line.", session: 1, providerLabel: label
            )))
        }
        return model
    }

    @Test func aConversationSuggestionShowsOnEveryParagraphOfItsSpeaker() {
        let model = conversed()
        let kate = Self.kate()
        #expect(paragraphs(model).map(model.nameState(of:)) == [.suggested(kate), .plain, .suggested(kate)])
    }

    @Test func aMatchOnTheParagraphsKeyWinsOverTheConversation() {
        let model = conversed()
        let bob = NameMatch(key: "1:F", name: "Bob", person: UUID(), state: .suggested, score: 0.7)
        model.apply(.speakers([
            Self.alex,
            SpeakerLabel(id: 1, name: "Speaker 1", providerKeys: ["1:A", "1:F"], matches: [Self.kate(), bob]),
            SpeakerLabel(id: 2, name: "Dan", providerKeys: ["1:B"]),
        ]))

        #expect(model.nameState(of: paragraphs(model)[2]) == .suggested(bob))
    }

    @Test func anAppliedConversationNameShowsAsApplied() {
        let applied = Self.kate(.applied)
        let model = conversed(applied)
        #expect(paragraphs(model).map(model.nameState(of:)) == [.applied(applied), .plain, .applied(applied)])
    }

    @Test func aTestCallShowsNoConversationName() {
        let model = conversed(meeting: Self.testMeeting())
        #expect(paragraphs(model).map(model.nameState(of:)) == [.plain, .plain, .plain])
    }

    @Test func thatsMeShowsOnlyOnAConversationSuggestionOfAnotherName() {
        let suggested = conversed()
        #expect(paragraphs(suggested).map(suggested.showsThatsMe(of:)) == [true, false, true])

        // The user's own name, ignoring case and diacritics.
        let own = conversed(Self.kate(name: "ÁLEX"))
        #expect(own.showsThatsMe(of: paragraphs(own)[0]) == false)

        let applied = conversed(Self.kate(.applied))
        #expect(applied.showsThatsMe(of: paragraphs(applied)[0]) == false)

        let voice = voiced()
        #expect(voice.showsThatsMe(of: paragraphs(voice)[0]) == false)

        let test = conversed(meeting: Self.testMeeting())
        #expect(test.showsThatsMe(of: paragraphs(test)[0]) == false)
    }

    @Test func theEvidenceCardQuotesTheLineAndWhoSaidIt() {
        let model = conversed()
        let card = MeetingWindowModel.EvidenceCard(
            quote: "Thanks Kate for setting this up", said: "Said at 00:04:40 by Dan"
        )

        #expect(paragraphs(model).map(model.evidence(of:)) == [card, nil, card])
    }

    @Test func theEvidenceSpeakerIsReadWhenShown() {
        let model = conversed()
        model.apply(.speakers([
            Self.alex,
            SpeakerLabel(id: 1, name: "Speaker 1", providerKeys: ["1:A", "1:F"], matches: [Self.kate()]),
            SpeakerLabel(id: 2, name: "Daniel", providerKeys: ["1:B"]),
        ]))
        #expect(model.evidence(of: paragraphs(model)[0])?.said == "Said at 00:04:40 by Daniel")

        // Edited and moved to the user: the quote is the stored copy, the speaker the segment's now.
        model.apply(.segmentUpdated(Segment(
            id: Self.saidByDan, speaker: 0, start: 280, end: 284, text: "Thanks for this.", session: 1,
            providerLabel: "B", edited: true
        )))
        #expect(model.evidence(of: paragraphs(model)[0])
            == .init(quote: "Thanks Kate for setting this up", said: "Said at 00:04:40 by Alex"))
    }

    @Test func theEvidenceCardLeavesOutTheSpeakerOfASegmentThatIsGone() {
        let model = conversed(Self.kate(evidence: UUID()))
        #expect(model.evidence(of: paragraphs(model)[0])
            == .init(quote: "Thanks Kate for setting this up", said: "Said at 00:04:40"))
    }

    @Test func onlyAConversationSuggestionHasAnEvidenceCard() {
        let applied = conversed(Self.kate(.applied))
        #expect(applied.evidence(of: paragraphs(applied)[0]) == nil)

        let voice = voiced()
        #expect(paragraphs(voice).map(voice.evidence(of:)) == [nil, nil, nil, nil])
    }

    @Test func theNamingIntroductionLinksToMeetingsSettings() {
        let model = conversed()
        model.apply(.naming(.introduced))

        #expect(model.notice?.text == "Mini Whisper now suggests speaker names from the conversation. The transcript"
            + " goes to Anthropic during the meeting.")
        #expect(model.notice?.opensMeetingSettings == true)
    }

    @Test func aNamingPauseTakesTheNoticeWithoutTheLink() {
        let model = conversed()
        model.apply(.naming(.introduced))
        model.apply(.naming(.paused("the Anthropic key was refused")))

        #expect(model.notice?.text == "Name suggestions paused: the Anthropic key was refused.")
        #expect(model.notice?.opensMeetingSettings == false)

        model.apply(.naming(.running))
        model.apply(.naming(.finished(.found(2))))
        #expect(model.notice?.text == "Name suggestions paused: the Anthropic key was refused.")

        model.apply(.notice("Speechmatics ignored some remembered voices. Rename those speakers to learn them again."))
        #expect(model.notice?.text
            == "Speechmatics ignored some remembered voices. Rename those speakers to learn them again.")
    }

    // MARK: - Suggest names on a stopped meeting

    /// A stopped meeting where Speaker 1 and Speaker 2 have no name and Dan has one.
    private func unnamed(key: Bool = true, meeting: Meeting = meeting(ended: true)) -> MeetingWindowModel {
        let model = model()
        model.show(meeting)
        model.apply(.speakers([
            Self.alex,
            SpeakerLabel(id: 1, name: "Speaker 1", providerKeys: ["1:A"]),
            SpeakerLabel(id: 2, name: "Speaker 2", providerKeys: ["1:B"]),
            SpeakerLabel(id: 3, name: "Dan", providerKeys: ["1:C"]),
        ]))
        model.apply(.state(.stopped))
        model.anthropicKeyPresent = key
        return model
    }

    @Test func theOfferCountsTheSpeakersWithNoName() {
        let model = unnamed()
        #expect(model.namingLine == .offer(open: 2))
        #expect(model.namingLine?.text == "2 speakers have no name.")

        model.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Speaker 1"), SpeakerLabel(id: 2, name: "Kate")]))
        #expect(model.namingLine == .offer(open: 1))
        #expect(model.namingLine?.text == "1 speaker has no name.")
    }

    @Test func withoutAKeyTheLineSaysSuggestNamesNeedsOne() {
        let model = unnamed(key: false)
        #expect(model.namingLine == .needsKey(open: 2))
        #expect(model.namingLine?.text == "2 speakers have no name. Suggest names needs an Anthropic key under Keys.")
    }

    @Test func aRequestShowsTheRunningLine() {
        let model = unnamed()
        model.apply(.naming(.running))

        #expect(model.isSuggestingNames)
        #expect(model.namingLine == .running)
        #expect(model.namingLine?.text == "Suggesting names from the transcript…")
    }

    @Test func foundNamesAreCountedAndTheOneSpeakerLeftWithoutIsNamed() {
        let model = unnamed()
        model.apply(.naming(.running))
        model.apply(.naming(.finished(.found(3))))
        #expect(model.isSuggestingNames == false)
        #expect(model.namingLine == .found(count: 3, stillOpen: nil))
        #expect(model.namingLine?.text == "3 names suggested.")

        // Speaker 1 holds a suggestion, so Speaker 2 is the one left with none.
        model.apply(.speakers([
            Self.alex,
            SpeakerLabel(id: 1, name: "Speaker 1", providerKeys: ["1:A"], matches: [Self.kate()]),
            SpeakerLabel(id: 2, name: "Speaker 2", providerKeys: ["1:B"]),
        ]))
        model.apply(.naming(.running))
        model.apply(.naming(.finished(.found(1))))
        #expect(model.namingLine == .found(count: 1, stillOpen: "Speaker 2"))
        #expect(model.namingLine?.text == "1 name suggested. Speaker 2 still has none.")
    }

    @Test func aManualRequestShowsWhenNothingWasFoundOrItFailed() {
        let model = unnamed()
        model.suggestNamesRequested()
        model.apply(.naming(.running))
        model.apply(.naming(.finished(.none)))
        #expect(model.namingLine == MeetingWindowModel.NamingLine.none)
        #expect(model.namingLine?.text == "No new names found.")

        model.suggestNamesRequested()
        model.apply(.naming(.running))
        model.apply(.naming(.finished(.failed("no internet connection"))))
        #expect(model.namingLine == .failed("no internet connection"))
        #expect(model.namingLine?.text == "Names not suggested: no internet connection.")
    }

    @Test(arguments: [NamingResult.none, .failed("Anthropic did not answer in time")])
    func aStopPassThatSuggestsNothingReturnsToTheOffer(_ result: NamingResult) {
        let model = unnamed()
        model.apply(.naming(.running))
        model.apply(.naming(.finished(result)))

        #expect(model.namingLine == .offer(open: 2))
    }

    @Test func aNewRequestClearsTheOutcome() {
        let model = unnamed()
        model.apply(.naming(.running))
        model.apply(.naming(.finished(.found(2))))

        model.suggestNamesRequested()
        #expect(model.namingLine == .offer(open: 2))
        model.apply(.naming(.running))
        #expect(model.namingLine == .running)
    }

    @Test func noLineInATestCallWithEveryoneNamedOrWhileLive() {
        let test = unnamed(meeting: Self.testMeeting())
        #expect(test.namingLine == nil)
        test.apply(.naming(.finished(.found(1))))
        #expect(test.namingLine == nil)

        let named = unnamed()
        named.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Kate"), SpeakerLabel(id: 2, name: "Dan")]))
        #expect(named.namingLine == nil)

        let live = model()
        live.show(Self.meeting())
        live.apply(.speakers([Self.alex, SpeakerLabel(id: 1, name: "Speaker 1")]))
        live.apply(.state(.recording))
        live.anthropicKeyPresent = true
        #expect(live.namingLine == nil)
    }

    @Test func aStoppedMeetingsCostIncludesNaming() {
        var meeting = Self.meeting(ended: true)
        meeting.billing.replacedSummaryCostUSD = 0.03106
        meeting.billing.namingCostUSD = 0.0284
        let model = model()

        model.show(meeting)

        #expect(model.costText == Pricing.dollars(0.3665 + 0.03106 + 0.0284))
    }

    @Test func aStoppedMeetingsCostIncludesFiling() {
        var meeting = Self.meeting(ended: true)
        meeting.billing.namingCostUSD = 0.0284
        meeting.billing.filingCostUSD = 0.0466
        let model = model()

        model.show(meeting)

        #expect(model.costText == Pricing.dollars(0.3665 + 0.0284 + 0.0466))
    }

    // MARK: - Filing

    @Test func aFilingEventSetsTheMeetingsFiling() {
        let model = model()
        #expect(model.filing == nil)
        var filing = MeetingFiling()
        filing.setProject("Northwind")
        filing.addTag("billing")

        model.apply(.filing(filing))

        #expect(model.filing == filing)
    }

    private static let projects = ["Website refresh", "hiring 2027", "Northwind rollout"]

    private func filingChooser(projects: [String] = projects, default name: String? = nil) -> MeetingWindowModel.Chooser {
        var config = Config()
        for project in projects { config.addProject(name: project, hint: "") }
        config.meetingDefaultProject = name
        return MeetingWindowModel.Chooser(
            config: config, platform: Self.current, accountName: "Alex", hasKey: { $0 == .speechmatics }
        )
    }

    /// A model over `projects` and `tags` in use; stopped with `filing` unless `filing` is nil.
    private func filed(
        _ filing: MeetingFiling? = nil, projects: [String] = projects, tags: [TagUse] = [], state: MeetingState = .stopped
    ) -> MeetingWindowModel {
        let model = MeetingWindowModel(
            chooser: filingChooser(projects: projects), timeZone: Self.utc, clock: ManualClock(),
            projects: { projects.map { MeetingProject(name: $0) } }, tagsInUse: { tags }
        )
        model.show(Self.meeting(ended: state == .stopped))
        model.apply(.state(state))
        if let filing { model.apply(.filing(filing)) }
        return model
    }

    private typealias Item = MeetingWindowModel.ProjectPillState.Item

    private static func menu(checked: String? = nil, noProject: Bool = false, extra: String? = nil) -> [Item] {
        var names = projects + (extra.map { [$0] } ?? [])
        names.sort { $0.caseInsensitiveCompare($1) == .orderedAscending }
        return names.map { Item(choice: .project($0), title: $0, checked: $0 == checked) } + [
            Item(choice: .none, title: "No project", checked: noProject, separated: true),
            Item(choice: .new, title: "New project…"),
        ]
    }

    @Test func anAssignedProjectSetsThePillAndIsChecked() throws {
        let model = filed(MeetingFiling(project: "Northwind rollout"))

        let pill = try #require(model.projectPill)
        #expect(pill.title == "Northwind rollout")
        #expect(pill.isSet)
        #expect(pill.items == Self.menu(checked: "Northwind rollout"))
        #expect(pill.items.map(\.title) == ["hiring 2027", "Northwind rollout", "Website refresh", "No project", "New project…"])
    }

    @Test func noProjectIsEmptyAndCheckedOnlyAfterAHandClear() throws {
        let unfiled = try #require(filed().projectPill)
        #expect(unfiled.title == "No project")
        #expect(unfiled.isSet == false)
        #expect(unfiled.items == Self.menu())

        var cleared = MeetingFiling(project: "Northwind rollout")
        cleared.clearProject()
        let pill = try #require(filed(cleared).projectPill)
        #expect(pill.title == "No project")
        #expect(pill.items == Self.menu(noProject: true))
    }

    @Test func aProjectNoLongerConfiguredIsListedCheckedAboveTheDivider() throws {
        let pill = try #require(filed(MeetingFiling(project: "Atlas migration")).projectPill)

        #expect(pill.title == "Atlas migration")
        #expect(pill.items == Self.menu(checked: "Atlas migration", extra: "Atlas migration"))
    }

    @Test func theLivePillFollowsTheFiling() throws {
        let model = filed(MeetingFiling(project: "hiring 2027"), state: .recording)

        #expect(try #require(model.projectPill).title == "hiring 2027")
        #expect(model.showsFilingRow == false)
        #expect(model.canAddTag == false)
    }

    @Test func tagChipsAndTheAddChipUntilTwelve() {
        var filing = MeetingFiling()
        for index in 1...11 { filing.addTag("tag \(index)") }
        let model = filed(filing)
        #expect(model.showsFilingRow)
        #expect(model.tags.count == 11)
        #expect(model.tags.first == "tag 1")
        #expect(model.canAddTag)

        filing.addTag("tag 12")
        model.apply(.filing(filing))
        #expect(model.tags.count == 12)
        #expect(model.canAddTag == false)
    }

    @Test func theSuggestionLineStaysUntilAcceptedOrDismissed() {
        var filing = MeetingFiling(suggestedProject: "Atlas migration")
        let model = filed(filing)
        #expect(model.projectSuggestion == "Atlas migration")

        filing.acceptSuggestion()
        model.apply(.filing(filing))
        #expect(model.projectSuggestion == nil)

        var dismissed = MeetingFiling(suggestedProject: "Atlas migration")
        dismissed.dismissSuggestion()
        model.apply(.filing(dismissed))
        #expect(model.projectSuggestion == nil)
    }

    @Test func tagSuggestionsListUpToSixTagsInUseThenAdd() {
        let uses = [
            TagUse(tag: "budget", count: 7), TagUse(tag: "pricing", count: 5), TagUse(tag: "q1 budget", count: 2),
            TagUse(tag: "budget review", count: 1),
        ]
        let model = filed(MeetingFiling(tags: ["budget review"]), tags: uses)

        #expect(model.tagSuggestions(for: "Bud") == [
            .init(value: "budget", title: "budget", detail: "7 meetings"),
            .init(value: "q1 budget", title: "q1 budget", detail: "2 meetings"),
            .init(value: "bud", title: "Add “bud”"),
        ])
        // A tag in use is offered once; one the meeting carries is not offered.
        #expect(model.tagSuggestions(for: "budget").map(\.title) == ["budget", "q1 budget"])
        #expect(model.tagSuggestions(for: "budget review").isEmpty)

        let many = (1...9).map { TagUse(tag: "topic \($0)", count: 10 - $0) }
        let six = filed(tags: many).tagSuggestions(for: "")
        #expect(six.map(\.value) == (1...6).map { "topic \($0)" })
        #expect(filed(tags: [TagUse(tag: "hiring", count: 1)]).tagSuggestions(for: "hir").first?.detail == "1 meeting")
    }

    @Test func textTagTextRefusesShowsTheHint() {
        let model = filed()

        #expect(model.tagHint(for: "far too many words here") == "One to three words, up to 30 characters")
        #expect(model.tagSuggestions(for: "far too many words here").isEmpty)
        #expect(model.tagHint(for: "pricing") == nil)
        #expect(model.tagHint(for: "  ") == nil)
    }

    @Test func newProjectOffersCreateWithTheCleanedName() {
        let model = filed()

        #expect(model.newProjectRow(for: "  Atlas ") == .init(value: "Atlas", title: "Create “Atlas”"))
        #expect(model.newProjectRow(for: " ") == nil)
    }

    @Test func aTestCallHasNoFilingControls() {
        let model = model()
        model.show(Self.testMeeting())
        model.apply(.state(.stopped))
        model.apply(.filing(MeetingFiling(suggestedProject: "Atlas", tags: ["pricing"])))

        #expect(model.projectPill == nil)
        #expect(model.showsFilingRow == false)
        #expect(model.tags.isEmpty)
        #expect(model.projectSuggestion == nil)
        #expect(model.canAddTag == false)
    }

    @Test func theChooserPreselectsAListedDefaultAndSaysSo() throws {
        let chooser = filingChooser(default: "northwind ROLLOUT")
        #expect(chooser.defaultProject == "Northwind rollout")
        let model = MeetingWindowModel(
            chooser: chooser, projects: { Self.projects.map { MeetingProject(name: $0) } }
        )

        #expect(model.chooserProject == "Northwind rollout")
        #expect(model.chooserProjectNote == "Your default. Clear it and the summary chooses.")
        let pill = try #require(model.projectPill)
        #expect(pill.title == "Northwind rollout")
        #expect(pill.items == Self.menu(checked: "Northwind rollout"))

        model.chooseProject("website REFRESH")
        #expect(model.chooserProject == "Website refresh")
        #expect(model.chooserProjectNote == nil)

        // No project here is no choice: the summary chooses, and nothing is checked.
        model.chooseProject(nil)
        #expect(model.chooserProject == nil)
        #expect(try #require(model.projectPill).items == Self.menu())
    }

    @Test func theChooserHoldsANewNameAndIgnoresAnUnlistedDefault() throws {
        #expect(filingChooser(default: "Atlas").defaultProject == nil)
        let model = MeetingWindowModel(
            chooser: filingChooser(default: "Atlas"), projects: { Self.projects.map { MeetingProject(name: $0) } }
        )
        #expect(model.chooserProject == nil)
        #expect(model.chooserProjectNote == nil)

        model.chooseProject("  Atlas  ")
        #expect(model.chooserProject == "Atlas")
        #expect(try #require(model.projectPill).items == Self.menu(checked: "Atlas", extra: "Atlas"))
    }
}
