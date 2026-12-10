import Foundation
import MWConfig
import MWMeetings
import Testing
@testable import MiniWhisper

@MainActor
@Suite struct MeetingsListModelTests {
    /// Monday 9 November 2026, 15:00 UTC.
    private nonisolated static let now = Date(timeIntervalSince1970: 1_794_236_400)
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func entry(
        _ title: String,
        hoursAgo: Double,
        duration: Double = 2932,
        mode: MeetingMode = .remote,
        speakers: Int = 3,
        cost: Double = 0.3976,
        summary: Bool = true,
        audio: Int = 23_000_000,
        excerpt: String = "The rollout stays on schedule.",
        engine: MeetingEngine = .speechmaticsStandard,
        test: TestCallTag? = nil,
        project: String? = nil,
        tags: [String]? = nil
    ) -> IndexEntry {
        let start = now.addingTimeInterval(-hoursAgo * 3600)
        return IndexEntry(
            id: UUID(), title: title, startedAt: start, endedAt: start.addingTimeInterval(duration), duration: duration,
            mode: mode, app: "Zoom", engine: engine, speakerCount: speakers, costUSD: cost,
            hasSummary: summary, audioBytes: audio, excerpt: excerpt, test: test, project: project, tags: tags
        )
    }

    private static func sprintPlanning(wer: Double? = nil) -> TestCallTag {
        TestCallTag(scenarioID: "sprint-planning", revision: 1, scenarioTitle: "Sprint planning", wer: wer)
    }

    /// The stub, except that every whole-meeting delete and every rename fails.
    private struct RefusingWrites: MeetingLibrary {
        let base: StubMeetingLibrary

        var isIndexMissing: Bool { base.isIndexMissing }
        func index() throws -> [IndexEntry] { try base.index() }
        func load(_ id: UUID) throws -> LoadedMeeting { try base.load(id) }
        func refreshIndex() async throws -> [IndexEntry] { try await base.refreshIndex() }
        func delete(_ id: UUID) async throws { throw CocoaError(.fileWriteNoPermission) }
        func deleteAudio(_ id: UUID) async throws { try await base.deleteAudio(id) }
        func retitle(_ id: UUID, to title: String) async throws { throw CocoaError(.fileWriteNoPermission) }
    }

    @MainActor
    private final class Harness {
        let library: StubMeetingLibrary
        private let source: any MeetingLibrary
        var openMeetings: Set<UUID> = []
        var opened: [UUID] = []
        var exports: [(kind: MeetingExporter.Kind, id: UUID)] = []
        var openRetitles: [String] = []
        var startedMeetings = 0
        var finderShows = 0
        var projects: [String] = []
        var reportedDeletions: [UUID] = []
        lazy var model = MeetingsListModel(deps: MeetingsListModel.Dependencies(
            library: source,
            now: { MeetingsListModelTests.now },
            calendar: MeetingsListModelTests.calendar,
            hotkey: { "⌃⌥⌘M" },
            isOpen: { [unowned self] in openMeetings.contains($0) },
            retitleOpen: { [unowned self] id, title in
                guard openMeetings.contains(id) else { return false }
                openRetitles.append(title)
                return true
            },
            open: { [unowned self] in opened.append($0) },
            export: { [unowned self] kind, id in exports.append((kind, id)) },
            startMeeting: { [unowned self] in startedMeetings += 1 },
            showInFinder: { [unowned self] in finderShows += 1 },
            deleted: { [unowned self] in reportedDeletions.append($0) },
            projects: { [weak self] in self?.projects ?? [] }
        ))

        init(_ library: StubMeetingLibrary, refusingWrites: Bool = false) {
            self.library = library
            source = refusingWrites ? RefusingWrites(base: library) : library
        }

        func loaded() async -> MeetingsListModel {
            await model.reload()
            return model
        }
    }

    private func rows(_ model: MeetingsListModel) -> [MeetingsListModel.Row] {
        model.days.flatMap(\.rows)
    }

    @Test func rowsGroupByDayNewestFirst() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Q4 planning", hoursAgo: 6 * 24),
            Self.entry("Northwind rollout sync", hoursAgo: 0.5),
            Self.entry("Design review", hoursAgo: 23),
            Self.entry("Standup", hoursAgo: 4),
        ]))
        let model = await harness.loaded()

        #expect(model.days.map(\.title) == ["Today", "Yesterday", "Tuesday 3 Nov"])
        #expect(model.days.map { $0.rows.map(\.title) } == [
            ["Northwind rollout sync", "Standup"], ["Design review"], ["Q4 planning"],
        ])
    }

    @Test func rowSubLineIsTheTopicsOrTheFirstSentence() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Weekly platform sync", hoursAgo: 1, excerpt: "Catalog entries · Additions requested"),
            Self.entry("Quarterly planning", hoursAgo: 2, excerpt: "The team agreed to move the launch to March."),
        ]))
        let rows = rows(await harness.loaded())

        #expect(rows.map(\.subLine) == [
            "Catalog entries · Additions requested", "The team agreed to move the launch to March.",
        ])
        #expect(rows.map(\.subLineIsTranscript) == [false, false])
        #expect(rows.map(\.mode) == [.remote, .remote])
    }

    @Test func rowSubLineQuotesTheFirstTranscriptLineWhenThereIsNoSummary() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Standup", hoursAgo: 2, summary: false, excerpt: "Morning everyone, let's start."),
            Self.entry("Silent", hoursAgo: 3, summary: false, excerpt: ""),
        ]))
        let rows = rows(await harness.loaded())

        #expect(rows.map(\.subLine) == ["\u{201C}Morning everyone, let's start.\u{201D}", ""])
        #expect(rows.map(\.subLineIsTranscript) == [true, true])
    }

    @Test func metaReadsDurationModeSpeakersCost() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Northwind rollout sync", hoursAgo: 0.5),
            Self.entry("Design review", hoursAgo: 23, duration: 4320, mode: .inRoom, speakers: 1, cost: 0.57),
            Self.entry("Q4 planning", hoursAgo: 30, duration: 7440, cost: 0.96, audio: 1_400_000_000),
        ]))
        let rows = rows(await harness.loaded())

        #expect(rows.map(\.meta) == [
            "48 min · Remote call · 3 speakers · $0.40",
            "1 h 12 min · In the room · 1 speaker · $0.57",
            "2 h 04 min · Remote call · 3 speakers · $0.96",
        ])
    }

    @Test func metaMarksNoSummary() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Standup", hoursAgo: 4, duration: 1620, speakers: 2, cost: 0.2, summary: false),
        ]))
        let rows = rows(await harness.loaded())

        #expect(rows.first?.meta == "27 min · Remote call · 2 speakers · $0.20 · No summary")
    }

    @Test func testCallMetaReadsDurationWerEngineCost() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry(
                "Test call · Sprint planning", hoursAgo: 226 / 60, duration: 125, cost: 0.0215, summary: false,
                audio: 2_000_000, engine: .assemblyaiStreaming, test: Self.sprintPlanning(wer: 0.064)
            ),
            Self.entry(
                "Test call · Budget review", hoursAgo: 5, duration: 125, cost: 0.0215,
                engine: .assemblyaiStreaming, test: Self.sprintPlanning()
            ),
            Self.entry("Sprint 14 planning", hoursAgo: 6),
        ]))
        let rows = rows(await harness.loaded())

        #expect(rows.map(\.meta) == [
            "2 min · WER 6.4% · AssemblyAI Universal-Streaming · $0.02",
            "2 min · AssemblyAI Universal-Streaming · $0.02",
            "48 min · Remote call · 3 speakers · $0.40",
        ])
        #expect(rows.map(\.isTest) == [true, true, false])
    }

    @Test func startTimeSitsApartFromTheMeta() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Northwind rollout sync", hoursAgo: 0.5),
            Self.entry("Standup", hoursAgo: 4),
        ]))
        let rows = rows(await harness.loaded())

        #expect(rows.map(\.time) == ["14:30", "11:00"])
        #expect(rows.allSatisfy { !$0.meta.contains($0.time) })
    }

    @Test func audioSizeStaysInTheExportMenuOnly() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Northwind rollout sync", hoursAgo: 1),
            Self.entry("Retro", hoursAgo: 2, audio: 0),
        ]))
        let rows = rows(await harness.loaded())

        #expect(rows.allSatisfy { !$0.meta.contains("Audio") && !$0.meta.contains("MB") })
        #expect(harness.model.exportItems(for: rows[0]).last?.title == "Delete audio (23 MB)")
        #expect(harness.model.exportItems(for: rows[1]).contains { $0.action == .deleteAudio } == false)
    }

    @Test func deleteIsBlockedWithHelpWhileOpen() async {
        let harness = Harness(StubMeetingLibrary([Self.entry("Northwind rollout sync", hoursAgo: 1)]))
        let model = await harness.loaded()
        let row = rows(model)[0]

        #expect(model.canDelete(row))
        #expect(model.deleteHelp(row) == nil)

        harness.openMeetings = [row.id]
        #expect(model.canDelete(row) == false)
        #expect(model.deleteHelp(row) == "This meeting is recording, on screen, or its summary is being written")
        model.requestDelete(row)
        #expect(model.pendingDeletion == nil)
    }

    @Test func footerCountsMeetingsAndAudio() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Northwind rollout sync", hoursAgo: 1),
            Self.entry("Standup", hoursAgo: 2, audio: 13_000_000),
            Self.entry("Retro", hoursAgo: 3, audio: 0),
        ]))
        #expect(await harness.loaded().footer == "3 meetings · 36 MB audio")

        let single = Harness(StubMeetingLibrary([Self.entry("Standup", hoursAgo: 2, audio: 0)]))
        #expect(await single.loaded().footer == "1 meeting")
    }

    @Test func emptyStateNamesTheHotkey() async {
        let model = await Harness(StubMeetingLibrary()).loaded()

        #expect(model.days.isEmpty)
        #expect(model.emptyState == "Press ⌃⌥⌘M or choose Start Meeting… from the menu bar. Mini Whisper transcribes"
            + " live with speaker labels, keeps your notes beside the transcript and writes a summary when you stop.")
        #expect(model.footer == "0 meetings")

        let some = await Harness(StubMeetingLibrary([Self.entry("Standup", hoursAgo: 1)])).loaded()
        #expect(some.emptyState == nil)
    }

    @Test func footerActionsStartAMeetingAndShowTheFolder() async {
        let harness = Harness(StubMeetingLibrary())
        let model = await harness.loaded()

        model.startMeeting()
        model.showInFinder()

        #expect(harness.startedMeetings == 1)
        #expect(harness.finderShows == 1)
    }

    @Test func exportMenuOffersDeleteAudioWithItsSize() async throws {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Northwind rollout sync", hoursAgo: 1),
            Self.entry("Retro", hoursAgo: 2, audio: 0),
        ]))
        let rows = rows(await harness.loaded())

        #expect(harness.model.exportItems(for: rows[0]).map(\.title) == [
            "Export transcript…", "Export summary…", "Export both…", "Delete audio (23 MB)",
        ])
        #expect(harness.model.exportItems(for: rows[1]).map(\.title) == [
            "Export transcript…", "Export summary…", "Export both…",
        ])

        harness.model.perform(try #require(harness.model.exportItems(for: rows[0]).first), on: rows[0])
        #expect(harness.exports.map(\.kind) == [.transcript])
        #expect(harness.exports.map(\.id) == [rows[0].id])

        harness.model.perform(try #require(harness.model.exportItems(for: rows[0]).last), on: rows[0])
        #expect(harness.model.pendingDeletion?.prompt == "Delete the audio of “Northwind rollout sync”?")
        await harness.model.confirmDeletion()
        #expect(harness.library.audioDeleted == [rows[0].id])
        let reloaded = try #require(self.rows(harness.model).first)
        #expect(harness.model.exportItems(for: reloaded).contains { $0.action == .deleteAudio } == false)
    }

    @Test func deleteAsksForConfirmationThenRemovesTheRow() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Northwind rollout sync", hoursAgo: 1),
            Self.entry("Standup", hoursAgo: 2),
        ]))
        let model = await harness.loaded()
        let standup = rows(model)[1]

        model.requestDelete(standup)
        #expect(model.pendingDeletion?.prompt == "Delete “Standup”?")
        #expect(harness.library.deleted.isEmpty)
        model.cancelDeletion()
        #expect(model.pendingDeletion == nil)

        model.requestDelete(standup)
        await model.confirmDeletion()
        #expect(harness.library.deleted == [standup.id])
        #expect(rows(model).map(\.title) == ["Northwind rollout sync"])
        #expect(model.pendingDeletion == nil)

        // A meeting with its window open stays.
        let northwind = rows(model)[0]
        harness.openMeetings = [northwind.id]
        #expect(model.canDelete(northwind) == false)
        model.requestDelete(northwind)
        #expect(model.pendingDeletion == nil)
    }

    // MARK: - The deleted hook (design v14 R20)

    @Test func deletingAMeetingReportsItsID() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Northwind rollout sync", hoursAgo: 1),
            Self.entry("Standup", hoursAgo: 2),
        ]))
        let model = await harness.loaded()
        let standup = rows(model)[1]

        model.requestDelete(standup)
        #expect(harness.reportedDeletions.isEmpty)
        await model.confirmDeletion()

        #expect(harness.reportedDeletions == [standup.id])
    }

    @Test func deletingOnlyTheAudioReportsNothing() async {
        let harness = Harness(StubMeetingLibrary([Self.entry("Northwind rollout sync", hoursAgo: 1)]))
        let model = await harness.loaded()
        let row = rows(model)[0]

        model.requestDelete(row, audioOnly: true)
        await model.confirmDeletion()

        #expect(harness.library.audioDeleted == [row.id])
        #expect(harness.reportedDeletions.isEmpty)
    }

    @Test func aFailedDeleteReportsNothing() async {
        let harness = Harness(StubMeetingLibrary([Self.entry("Standup", hoursAgo: 1)]), refusingWrites: true)
        let model = await harness.loaded()
        let row = rows(model)[0]

        model.requestDelete(row)
        await model.confirmDeletion()

        #expect(model.errorMessage != nil)
        #expect(rows(model).map(\.id) == [row.id])
        #expect(harness.reportedDeletions.isEmpty)
    }

    @Test func renameUpdatesTheRowAndTheStore() async {
        let harness = Harness(StubMeetingLibrary([
            Self.entry("Zoom · 9 Nov 2026 14:30", hoursAgo: 1),
            Self.entry("Standup", hoursAgo: 2),
        ]))
        let model = await harness.loaded()
        let first = rows(model)[0]

        await model.rename(first, to: "  Northwind rollout sync ")
        #expect(harness.library.retitled == ["Northwind rollout sync"])
        #expect(rows(model).map(\.title) == ["Northwind rollout sync", "Standup"])

        await model.rename(first, to: "   ")
        #expect(harness.library.retitled == ["Northwind rollout sync"])

        // An open meeting renames through its window, which writes the store.
        let standup = rows(model)[1]
        harness.openMeetings = [standup.id]
        await model.rename(standup, to: "Daily standup")
        #expect(harness.openRetitles == ["Daily standup"])
        #expect(harness.library.retitled == ["Northwind rollout sync"])
    }

    @Test func aFailedRenameKeepsItsErrorAfterTheReload() async {
        let harness = Harness(StubMeetingLibrary([Self.entry("Standup", hoursAgo: 1)]), refusingWrites: true)
        let model = await harness.loaded()

        await model.rename(rows(model)[0], to: "Daily standup")

        #expect(model.errorMessage != nil)
        #expect(rows(model).map(\.title) == ["Standup"])
    }

    @Test func missingIndexTriggersRefreshIndex() async {
        let library = StubMeetingLibrary([Self.entry("Standup", hoursAgo: 1)])
        library.indexMissing = true
        let harness = Harness(library)

        let model = await harness.loaded()
        #expect(library.refreshes == 1)
        #expect(rows(model).map(\.title) == ["Standup"])

        await model.reload()
        #expect(library.refreshes == 1)
    }

    @Test func openOpensTheMeeting() async {
        let harness = Harness(StubMeetingLibrary([Self.entry("Standup", hoursAgo: 1)]))
        let model = await harness.loaded()

        await model.open(rows(model)[0])

        #expect(harness.opened == [rows(model)[0].id])
    }

    // MARK: - Filter (design v13 R12)

    /// Five meetings: two under Northwind rollout, one under Hiring 2027, one unfiled and one test call.
    private static func filed() -> [IndexEntry] {
        [
            entry("Pricing review", hoursAgo: 1, audio: 10_000_000, project: "Northwind rollout",
                  tags: ["pricing", "q1 budget"]),
            entry("Onboarding walk-through", hoursAgo: 2, project: "Northwind rollout", tags: ["onboarding"]),
            entry("Interview debrief", hoursAgo: 3, project: "Hiring 2027", tags: ["pricing"]),
            entry("Data centre move", hoursAgo: 4, tags: ["pricing"]),
            entry("Test call · Sprint planning", hoursAgo: 5, test: sprintPlanning()),
        ]
    }

    private func titles(_ model: MeetingsListModel) -> [String] {
        rows(model).map(\.title)
    }

    @Test func aNewModelHoldsNoFilter() async {
        let model = await Harness(StubMeetingLibrary(Self.filed())).loaded()

        #expect(model.filter == MeetingsListModel.Filter())
        #expect(model.filter.isActive == false)
        #expect(model.projectMenuTitle == "Project: All")
        #expect(model.tagMenuTitle == "Tag: All")
        #expect(titles(model).count == 5)
    }

    @Test func projectChoicesJoinConfiguredAndIndexedNames() async {
        let harness = Harness(StubMeetingLibrary(Self.filed() + [
            Self.entry("Kick-off", hoursAgo: 6, project: "website refresh"),
        ]))
        harness.projects = ["Website refresh", "alpha", "Northwind rollout"]
        let model = await harness.loaded()

        let choices = model.projectChoices
        #expect(choices.map(\.title) == [
            "All", "alpha", "Hiring 2027", "Northwind rollout", "Website refresh", "No project",
        ])
        #expect(choices.map(\.value) == [
            .all, .named("alpha"), .named("Hiring 2027"), .named("Northwind rollout"), .named("Website refresh"), .none,
        ])
        #expect(choices.map(\.separated) == [false, false, false, false, false, true])
        #expect(choices.map(\.checked) == [true, false, false, false, false, false])

        model.filter.project = .named("Hiring 2027")
        #expect(model.projectChoices.filter(\.checked).map(\.title) == ["Hiring 2027"])
        model.filter.project = .none
        #expect(model.projectChoices.filter(\.checked).map(\.title) == ["No project"])
    }

    @Test func tagChoicesAreTheFortyMostUsedAlphabeticallyPlusTheSetTag() async throws {
        // 40 tags on two meetings each, then one on a single meeting.
        let common = (0..<40).map { String(format: "tag %02d", 39 - $0) }
        let entries = common.flatMap { tag in
            [Self.entry("A", hoursAgo: 1, tags: [tag]), Self.entry("B", hoursAgo: 2, tags: [tag])]
        } + [Self.entry("Rare", hoursAgo: 3, tags: ["a rare one"])]
        let model = await Harness(StubMeetingLibrary(entries)).loaded()

        let choices = model.tagChoices
        #expect(choices.first?.title == "All")
        #expect(choices.first?.value == nil)
        #expect(choices.dropFirst().map(\.title) == common.sorted())
        #expect(choices.contains { $0.title == "a rare one" } == false)

        model.filter.tag = "a rare one"
        let set = model.tagChoices
        #expect(set.dropFirst().map(\.title) == (common + ["a rare one"]).sorted())
        #expect(set.filter(\.checked).map(\.value) == ["a rare one"])
    }

    @Test func filterByProjectIgnoringCase() async {
        let model = await Harness(StubMeetingLibrary(Self.filed())).loaded()

        model.filter.project = .named("northwind ROLLOUT")
        #expect(titles(model) == ["Pricing review", "Onboarding walk-through"])
    }

    @Test func noProjectLeavesOutTestCalls() async {
        let model = await Harness(StubMeetingLibrary(Self.filed())).loaded()

        model.filter.project = .none
        #expect(titles(model) == ["Data centre move"])
        #expect(model.projectMenuTitle == "Project: No project")
    }

    @Test func filterByTagAndByBoth() async {
        let model = await Harness(StubMeetingLibrary(Self.filed())).loaded()

        model.filter.tag = "pricing"
        #expect(titles(model) == ["Pricing review", "Interview debrief", "Data centre move"])
        #expect(model.tagMenuTitle == "Tag: pricing")

        model.filter.project = .named("Northwind rollout")
        #expect(titles(model) == ["Pricing review"])
        #expect(model.projectMenuTitle == "Project: Northwind rollout")

        model.filter.project = .none
        #expect(titles(model) == ["Data centre move"])
    }

    @Test func footerCountsTheMatchesWithoutAudioWhileFiltered() async {
        let model = await Harness(StubMeetingLibrary(Self.filed())).loaded()
        #expect(model.footer == "5 meetings · 102 MB audio")

        model.filter.project = .named("Northwind rollout")
        #expect(model.footer == "2 of 5 meetings")

        model.filter.tag = "nothing"
        #expect(model.footer == "0 of 5 meetings")
    }

    @Test func noMatchesNamesTheFilter() async {
        let model = await Harness(StubMeetingLibrary(Self.filed())).loaded()
        #expect(model.noMatches == nil)

        model.filter = MeetingsListModel.Filter(project: .named("Hiring 2027"), tag: "onboarding")
        #expect(model.noMatches == MeetingsListModel.NoMatches(
            title: "No meetings match", detail: "Nothing is filed under Hiring 2027 with the tag onboarding."
        ))
        #expect(model.emptyState == nil)

        model.filter = MeetingsListModel.Filter(project: .named("Website refresh"))
        #expect(model.noMatches?.detail == "Nothing is filed under Website refresh.")

        model.filter = MeetingsListModel.Filter(project: .none, tag: "onboarding")
        #expect(model.noMatches?.detail == "No meetings without a project have the tag onboarding.")

        model.filter = MeetingsListModel.Filter(tag: "roadmap")
        #expect(model.noMatches?.detail == "No meetings have the tag roadmap.")

        model.resetFilter()
        #expect(model.filter == MeetingsListModel.Filter())
        #expect(model.noMatches == nil)
        #expect(titles(model).count == 5)
    }

    @Test func reloadKeepsAFilterValueThatStillExists() async {
        let harness = Harness(StubMeetingLibrary(Self.filed()))
        harness.projects = ["Website refresh"]
        let model = await harness.loaded()
        model.filter = MeetingsListModel.Filter(project: .named("Northwind rollout"), tag: "onboarding")

        await model.reload()
        #expect(model.filter == MeetingsListModel.Filter(project: .named("Northwind rollout"), tag: "onboarding"))

        // A configured project with no meetings still exists.
        model.filter = MeetingsListModel.Filter(project: .named("Website refresh"))
        await model.reload()
        #expect(model.filter.project == .named("Website refresh"))

        model.filter = MeetingsListModel.Filter(project: .none)
        await model.reload()
        #expect(model.filter.project == .none)
    }

    @Test func reloadTakesTheCurrentSpellingOfTheProject() async {
        let model = await Harness(StubMeetingLibrary(Self.filed())).loaded()
        model.filter.project = .named("HIRING 2027")

        await model.reload()
        #expect(model.filter.project == .named("Hiring 2027"))
    }

    @Test func reloadResetsAVanishedProjectOrTag() async throws {
        let harness = Harness(StubMeetingLibrary(Self.filed()))
        harness.projects = ["Hiring 2027"]
        let model = await harness.loaded()
        let debrief = try #require(rows(model).first { $0.title == "Interview debrief" })
        let onboarding = try #require(rows(model).first { $0.title == "Onboarding walk-through" })
        model.filter = MeetingsListModel.Filter(project: .named("Hiring 2027"), tag: "onboarding")

        // Deleted in Settings: gone from the config and from its only meeting.
        harness.projects = []
        try await harness.library.delete(debrief.id)
        await model.reload()
        #expect(model.filter == MeetingsListModel.Filter(tag: "onboarding"))

        // The last meeting carrying the tag.
        try await harness.library.delete(onboarding.id)
        await model.reload()
        #expect(model.filter == MeetingsListModel.Filter())
    }

    @Test func rowsCarryTheirProjectForTheMeta() async {
        let model = await Harness(StubMeetingLibrary(Self.filed())).loaded()

        #expect(rows(model).map(\.project) == ["Northwind rollout", "Northwind rollout", "Hiring 2027", nil, nil])
        #expect(rows(model).first?.meta == "48 min · Remote call · 3 speakers · $0.40")
    }
}
