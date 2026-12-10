import Foundation
import MWConfig
import MWGraph
import MWHistory
import MWMeetingPipeline
import MWMeetings
import MWPaste
import MWPipeline
import MWStats
import MWStreaming
import MWUsage
import Testing
@testable import MiniWhisper

/// The wiring between the sidebar, its pages and the search (design §5.7, §5.11, §5.12).
@MainActor
@Suite(.timeLimit(.minutes(1))) struct MainWindowModelTests {
    /// Monday 9 November 2026, 15:00 UTC.
    private nonisolated static let now = Date(timeIntervalSince1970: 1_794_236_400)

    private struct NoPaster: Pasting {
        func paste(_ text: String, into pid: pid_t, submit: SubmitKey?) async throws {}
    }

    private struct NoPasteboard: PasteboardAccess {
        func snapshot() -> PasteboardSnapshot { PasteboardSnapshot(items: []) }
        func write(_ text: String) -> Int { 0 }
        var changeCount: Int { 0 }
        func restore(_ snapshot: PasteboardSnapshot) {}
    }

    private struct OpenFailed: LocalizedError {
        var errorDescription: String? { "meeting.json is unreadable" }
    }

    @MainActor
    private final class Harness {
        let directory: URL
        let history: HistoryStore
        let library: StubMeetingLibrary
        let secrets = FakeSecrets()
        let hotkeys = FakeHotkeys()
        var opened: [UUID] = []
        var openFails = false
        var pagesLeft = 0
        var pagesEntered = 0
        var liveShown = 0
        var timelineReports = 0
        var graphRequests: [GraphRequest] = []
        var backfillSurveys = 0
        var foldsWritten: [Bool] = []
        var statsRefreshes = 0
        lazy var model: MainWindowModel = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            let now = MainWindowModelTests.now
            let meetings = MeetingsListModel(deps: MeetingsListModel.Dependencies(
                library: library,
                now: { now },
                calendar: calendar,
                hotkey: { "⌃⌥⌘M" },
                isOpen: { _ in false },
                retitleOpen: { _, _ in false },
                open: { _ in },
                export: { _, _ in },
                startMeeting: {},
                showInFinder: {},
                deleted: { _ in }
            ))
            let dictations = HistoryListModel(deps: HistoryListModel.Dependencies(
                history: history,
                paster: NoPaster(),
                pasteboard: NoPasteboard(),
                isRunning: { _ in false },
                retentionDays: { 7 },
                clock: ManualClock(),
                now: { now },
                previousApp: { nil },
                hide: {},
                activate: { _ in },
                correct: { _ in },
                changed: {}
            ))
            let search = SearchModel(deps: SearchModel.Dependencies(
                library: library, history: history, clock: ManualClock(), now: { now }, calendar: calendar
            ))
            let settings = SettingsModel(config: Config(), deps: SettingsModel.Dependencies(
                store: ConfigStore(directory: directory),
                secrets: secrets,
                hotkeys: hotkeys,
                sounds: FakeSounds(),
                updates: FakeUpdater(),
                platform: PlatformInfo(osMajor: 14, locale: Locale(identifier: "en_US")),
                assetStatus: { .unavailable },
                installAssets: {},
                prompts: PromptFiles(
                    directory: directory,
                    bundledCleanup: directory.appendingPathComponent("default_prompt.txt"),
                    bundledTranscribe: directory.appendingPathComponent("default_transcribe_prompt.txt"),
                    bundledSummary: directory.appendingPathComponent("default_summary_prompt.txt")
                ),
                apps: StubApps(),
                pruneHistory: { _ in },
                clearHistory: {},
                openCorrection: { _ in },
                // Weak: a test that does not await the refresh ends before it runs.
                backfill: BackfillModel.Dependencies(survey: { @MainActor [weak self] in
                    self?.backfillSurveys += 1
                    return BackfillSurvey(candidates: [UUID()], unsummarised: 2, estimateUSD: 0.03)
                })
            ))
            let timeline = TimelineModel(deps: TimelineModel.Dependencies(
                report: { @MainActor [unowned self, calendar] in
                    timelineReports += 1
                    return MainWindowModelTests.emptyTimeline(calendar: calendar)
                },
                reconcile: { false },
                progress: AsyncStream { $0.finish() },
                openMeeting: { _ in },
                openSettings: {}
            ))
            let graph = GraphModel(deps: GraphModel.Dependencies(
                content: { @MainActor [unowned self] request in
                    graphRequests.append(request)
                    return GraphContent(
                        request: request,
                        graph: MeetingGraph.build([], people: PersonIndex(people: []), kinds: request.kinds),
                        movers: nil, cloud: nil, awaitingFiling: 0
                    )
                },
                reconcile: { false },
                openMeeting: { _ in },
                search: { _ in },
                openMeetingsSettings: {},
                save: { _ in }
            ))
            return MainWindowModel(
                meetings: meetings,
                dictations: dictations,
                search: search,
                settings: settings,
                timeline: timeline,
                graph: graph,
                deps: MainWindowModel.Dependencies(
                    openMeeting: { [unowned self] id in
                        if openFails { throw OpenFailed() }
                        opened.append(id)
                    },
                    showLiveMeeting: { [unowned self] in liveShown += 1 },
                    meetingPageLeft: { [unowned self] in pagesLeft += 1 },
                    meetingEntered: { [unowned self] in pagesEntered += 1 },
                    foldStats: { [unowned self] in foldsWritten.append($0) },
                    refreshStats: { [unowned self] in statsRefreshes += 1 }
                )
            )
        }()

        init(_ library: StubMeetingLibrary = StubMeetingLibrary()) {
            self.library = library
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("mw-main-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let now = MainWindowModelTests.now
            history = HistoryStore(
                url: directory.appendingPathComponent("history.jsonl"), retention: { 7 }, now: { now }
            )
        }

        func cleanUp() { try? FileManager.default.removeItem(at: directory) }
    }

    private nonisolated static func emptyTimeline(calendar: Calendar) -> TimelineContent {
        TimelineContent(
            report: TimelineStats.compute(TimelineInputs(
                snapshot: StatsSnapshot(), kept: [:], typingWPM: 40, now: now, calendar: calendar
            )),
            since: nil
        )
    }

    private static func entry(_ title: String) -> IndexEntry {
        IndexEntry(
            id: UUID(), title: title, startedAt: now.addingTimeInterval(-3600), endedAt: now, duration: 3600,
            mode: .remote, app: nil, engine: .speechmaticsStandard, speakerCount: 2, costUSD: 0.4,
            hasSummary: true, audioBytes: 0, excerpt: "Catalog entries"
        )
    }

    @Test func typingAQueryShowsResultsAndSearches() {
        let harness = Harness()
        defer { harness.cleanUp() }

        harness.model.query = "catalog"

        #expect(harness.model.navigation.destination == .search)
        #expect(harness.model.navigation.query == "catalog")
        #expect(harness.model.search.query == "catalog")
    }

    @Test func leavingResultsEmptiesTheSearch() {
        let harness = Harness()
        defer { harness.cleanUp() }

        harness.model.query = "catalog"
        harness.model.navigation.go(.dictations)

        #expect(harness.model.query == "")
        #expect(harness.model.search.query == "")
    }

    @Test func clearingTheQueryReturnsToThePageBefore() {
        let harness = Harness()
        defer { harness.cleanUp() }

        harness.model.navigation.go(.dictations)
        harness.model.query = "catalog"
        #expect(harness.model.navigation.destination == .search)
        harness.model.query = ""

        #expect(harness.model.navigation.destination == .dictations)
        #expect(harness.model.search.query == "")
    }

    @Test func enteringAPageReloadsIt() async throws {
        let harness = Harness(StubMeetingLibrary([Self.entry("Weekly platform sync")]))
        defer { harness.cleanUp() }
        try await harness.history.append(HistoryEntry(timestamp: Self.now, text: "Move the review", appName: "Mail"))

        harness.model.navigation.go(.meetings)
        await harness.model.loading?.value
        #expect(harness.model.meetings.days.flatMap(\.rows).map(\.title) == ["Weekly platform sync"])

        harness.model.navigation.go(.dictations)
        await harness.model.loading?.value
        #expect(harness.model.dictations.days.flatMap(\.rows).map(\.text) == ["Move the review"])
    }

    @Test func enteringTimelineReloadsWithReplay() async {
        let harness = Harness()
        defer { harness.cleanUp() }
        let timeline = harness.model.timeline
        timeline.anchor = .records

        harness.model.navigation.go(.timeline)
        await harness.model.loading?.value

        #expect(timeline.playID == 1)
        #expect(timeline.anchor == nil)
        #expect(harness.timelineReports == 1)
    }

    @Test func returningToTimelineReloadsWithoutReplay() async {
        let harness = Harness()
        defer { harness.cleanUp() }
        let timeline = harness.model.timeline
        harness.model.navigation.go(.timeline)
        await harness.model.loading?.value
        timeline.anchor = .records
        timeline.selectedYear = 2025
        harness.model.showMeeting(Self.meeting(), actions: Self.noActions)

        harness.model.navigation.back()
        await harness.model.loading?.value

        #expect(harness.model.navigation.destination == .timeline)
        #expect(timeline.playID == 1)
        #expect(timeline.anchor == .records)
        #expect(timeline.selectedYear == 2025)
        #expect(harness.timelineReports == 2)
    }

    @Test func enteringGraphReloadsWithReplay() async {
        let harness = Harness()
        defer { harness.cleanUp() }
        let graph = harness.model.graph
        graph.anchor = .words

        harness.model.navigation.go(.graph)
        await harness.model.loading?.value

        #expect(graph.playID == 1)
        #expect(graph.anchor == nil)
        #expect(graph.state == .empty)
        #expect(harness.graphRequests == [GraphRequest()])
    }

    @Test func returningToGraphReloadsWithoutReplay() async {
        let harness = Harness()
        defer { harness.cleanUp() }
        let graph = harness.model.graph
        harness.model.navigation.go(.graph)
        await harness.model.loading?.value
        graph.anchor = .words
        harness.model.showMeeting(Self.meeting(), actions: Self.noActions)

        harness.model.navigation.back()
        await harness.model.loading?.value

        #expect(harness.model.navigation.destination == .graph)
        #expect(graph.playID == 1)
        #expect(graph.anchor == .words)
        #expect(harness.graphRequests.count == 2)
    }

    @Test func escOnGraphStepsBackAndElsewhereLeavesItsFocus() async {
        let harness = Harness()
        defer { harness.cleanUp() }
        let graph = harness.model.graph
        let facet = MeetingFacet(
            id: UUID(), start: Self.now.addingTimeInterval(-86_400), duration: 1_800, title: "Weekly sync",
            speakers: [SpeakerRef(id: 1, name: "Orla", isUser: false, person: nil)], project: "Harbour app", tags: [],
            awaitsFiling: false
        )
        harness.model.navigation.go(.graph)
        await harness.model.loading?.value
        graph.show(GraphContent(
            request: GraphRequest(),
            graph: MeetingGraph.build([facet], people: PersonIndex(people: []), kinds: .both),
            movers: nil, cloud: nil, awaitingFiling: 0
        ))
        graph.push("name:orla")
        graph.push("project:harbour app")

        harness.model.cancelOperation()
        #expect(graph.stack == ["name:orla"])
        harness.model.cancelOperation()
        harness.model.cancelOperation()
        #expect(graph.stack.isEmpty)

        graph.push("name:orla")
        harness.model.navigation.go(.timeline)
        await harness.model.loading?.value
        harness.model.cancelOperation()
        #expect(graph.stack == ["name:orla"])
    }

    @Test func theGraphFollowsTheConfig() {
        let harness = Harness()
        defer { harness.cleanUp() }
        var config = Config()
        config.graphRange = "90d"
        config.graphNodes = "people"
        config.graphView = "3d"
        config.graphCloudWords = 70

        harness.model.apply(config)

        let graph = harness.model.graph
        #expect(graph.range == .last90Days)
        #expect(graph.kinds == .people)
        #expect(graph.dimensions == .three)
        #expect(graph.cloudWords == 70)
    }

    @Test func enteringSettingsSurveysTagOlderMeetings() async {
        let harness = Harness()
        defer { harness.cleanUp() }

        harness.model.navigation.go(.settings)
        await harness.model.loading?.value

        #expect(harness.backfillSurveys == 1)
        #expect(harness.model.settings.backfill.survey.unsummarised == 2)
    }

    @Test func aDictationResultOpensDictationsWithItsRowSelected() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        let dictation = HistoryEntry(timestamp: Self.now, text: "Thanks for the catalog notes", appName: "Mail")
        try await harness.history.append(dictation)

        harness.model.query = "catalog"
        harness.model.navigation.revealDictation(dictation.id)
        await harness.model.loading?.value

        #expect(harness.model.navigation.destination == .dictations)
        #expect(harness.model.dictations.selection == dictation.id)
        #expect(harness.model.search.query == "")
    }

    @Test func aMeetingResultOpensTheMeeting() async {
        let harness = Harness()
        defer { harness.cleanUp() }
        let id = UUID()

        harness.model.query = "catalog"
        await harness.model.openMeeting(id)

        #expect(harness.opened == [id])
        #expect(harness.model.openError == nil)
    }

    @Test func aMeetingThatFailsToOpenShowsTheReasonAndTheResultsStay() async {
        let harness = Harness()
        defer { harness.cleanUp() }
        harness.openFails = true

        harness.model.query = "catalog"
        await harness.model.openMeeting(UUID())

        #expect(harness.model.openError == "meeting.json is unreadable")
        #expect(harness.model.navigation.destination == .search)

        harness.model.query = "catalogue"
        #expect(harness.model.openError == nil)
    }

    @Test func usageTableFollowsTheTotals() {
        let harness = Harness()
        defer { harness.cleanUp() }
        let totals = UsageTotals(
            today: DayUsage(inputTokens: 1234, outputTokens: 340, streamedSeconds: ["on_device": 200], costUSD: 0.12),
            month: DayUsage(inputTokens: 48_600, outputTokens: 9100, streamedSeconds: ["speechmatics": 8040], costUSD: 1.5)
        )

        #expect(harness.model.usageTable == Pricing.usageTable(UsageTotals()))
        harness.model.usage = totals

        #expect(harness.model.usageTable == Pricing.usageTable(totals))
        #expect(harness.model.usageTable.month.audio == "2h 14m")
    }

    @Test func enteringSettingsRereadsTheKeys() {
        let harness = Harness()
        defer { harness.cleanUp() }
        let settings = harness.model.settings
        harness.secrets.stored[.openai] = "sk-test-5678"
        #expect(settings.mask(for: .openai).isEmpty)

        harness.model.navigation.go(.settings)

        #expect(harness.model.navigation.destination == .settings)
        #expect(settings.mask(for: .openai) == "sk-…5678")
    }

    @Test func leavingSettingsCancelsHotkeyCapture() {
        let harness = Harness()
        defer { harness.cleanUp() }
        let settings = harness.model.settings
        let previous = settings.display(.paste)
        harness.model.navigation.go(.settings)
        settings.selection = .hotkeys
        settings.beginCapture(.paste)

        harness.model.navigation.go(.meetings)

        #expect(harness.hotkeys.cancelled == 1)
        #expect(settings.capturing == nil)
        #expect(settings.display(.paste) == previous)
    }

    private static func meeting() -> MeetingWindowModel {
        MeetingWindowModel(chooser: MeetingWindowModel.Chooser(
            config: Config(), platform: PlatformInfo(osMajor: 26, osMinor: 0), accountName: "Alex", hasKey: { _ in true }
        ))
    }

    private static var noActions: MeetingActions {
        MeetingActions(
            start: {}, startTestCall: { _ in }, cancel: {}, pauseOrResume: {}, stop: {}, skipLine: {},
            rename: { _, _ in }, addNote: { _ in }, summarise: {}, edit: { _, _ in }, reassign: { _, _ in },
            retitle: { _ in }, export: { _ in }, openSettings: {}, back: {}, copySummary: {}, regenerate: {}
        )
    }

    @Test func showMeetingPresentsTheSessionAndLeavingThePageClearsIt() {
        let harness = Harness()
        defer { harness.cleanUp() }
        let meeting = Self.meeting()
        harness.model.navigation.go(.dictations)

        harness.model.showMeeting(meeting, actions: Self.noActions)

        #expect(harness.model.navigation.destination == .meeting)
        #expect(harness.model.navigation.origin == .dictations)
        #expect(harness.model.presented?.model === meeting)

        harness.model.navigation.back()

        #expect(harness.model.navigation.destination == .dictations)
        #expect(harness.model.presented == nil)
        #expect(harness.pagesLeft == 1)
    }

    @Test func enteringTheMeetingPageTellsTheMeetings() {
        let harness = Harness()
        defer { harness.cleanUp() }

        harness.model.showMeeting(Self.meeting(), actions: Self.noActions)
        #expect(harness.pagesEntered == 1)

        harness.model.navigation.go(.dictations)
        #expect(harness.pagesEntered == 1)
    }

    @Test func presentingAnotherSessionOnTheMeetingPageDoesNotLeaveIt() {
        let harness = Harness()
        defer { harness.cleanUp() }
        let next = Self.meeting()
        harness.model.showMeeting(Self.meeting(), actions: Self.noActions)

        harness.model.showMeeting(next, actions: Self.noActions)

        #expect(harness.model.presented?.model === next)
        #expect(harness.model.navigation.origin == .meetings)
        #expect(harness.pagesLeft == 0)
    }

    // MARK: - Sidebar statistics

    /// One delivered dictation today.
    private static func sidebarStats() throws -> SidebarStats {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        return try #require(SidebarStats(
            snapshot: StatsSnapshot(days: [DayRow(day: "2026-11-09", delivered: 1, words: 12)]), typingWPM: 40,
            now: now, calendar: calendar
        ))
    }

    @Test func foldFlipsAtOnceAndWritesTheConfig() {
        let harness = Harness()
        defer { harness.cleanUp() }
        #expect(!harness.model.statsFolded)

        harness.model.toggleStatsFold()
        #expect(harness.model.statsFolded)
        #expect(harness.foldsWritten == [true])

        harness.model.toggleStatsFold()
        #expect(!harness.model.statsFolded)
        #expect(harness.foldsWritten == [true, false])
    }

    @Test func applyingTheConfigConfirmsTheFold() {
        let harness = Harness()
        defer { harness.cleanUp() }
        var config = Config()
        config.timelineSidebarFolded = true

        harness.model.apply(config)
        #expect(harness.model.statsFolded)

        config.timelineSidebarFolded = false
        harness.model.apply(config)
        #expect(!harness.model.statsFolded)
        #expect(harness.foldsWritten.isEmpty)
    }

    @Test func theBlockIsHiddenWhileSettingsShows() throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        harness.model.sidebarStats = try Self.sidebarStats()
        #expect(harness.model.showsStats)

        harness.model.navigation.go(.settings)
        #expect(!harness.model.showsStats)

        harness.model.navigation.go(.dictations)
        #expect(harness.model.showsStats)
    }

    @Test func theUsageTableIsHiddenWhileSettingsShows() {
        let harness = Harness()
        defer { harness.cleanUp() }
        #expect(harness.model.showsUsage)

        harness.model.navigation.go(.settings)
        #expect(!harness.model.showsUsage)

        harness.model.navigation.go(.meetings)
        #expect(harness.model.showsUsage)
    }

    @Test func theBlockIsHiddenUntilThereIsData() throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        #expect(!harness.model.showsStats)

        harness.model.sidebarStats = try Self.sidebarStats()
        #expect(harness.model.showsStats)
    }

    @Test func comingForwardRefreshes() {
        let harness = Harness()
        defer { harness.cleanUp() }

        harness.model.windowCameForward()

        #expect(harness.statsRefreshes == 1)
    }

    @Test func clickingTheBlockOpensTimeline() async {
        let harness = Harness()
        defer { harness.cleanUp() }

        harness.model.openTimeline()
        await harness.model.loading?.value

        #expect(harness.model.navigation.destination == .timeline)
        #expect(harness.model.timeline.playID == 1)
    }

    @Test func recordingPillShowsTheLiveMeeting() {
        let harness = Harness()
        defer { harness.cleanUp() }
        let live = Self.meeting()

        harness.model.liveMeeting = live
        harness.model.showLiveMeeting()

        #expect(harness.model.liveMeeting === live)
        #expect(harness.liveShown == 1)
    }
}
