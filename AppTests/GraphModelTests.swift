import Foundation
import MWConfig
import MWGraph
import MWStats
import Testing
@testable import MiniWhisper

/// The Graph page's state: reload and return, the focus stack, clicks, switches and its states
/// (design §5 Control flow › Graph opens, Clicks, Switches; R3, R8, R10, R11, R13, R14, R17, R21, R34).
@MainActor
@Suite(.timeLimit(.minutes(1))) struct GraphModelTests {
    /// Saturday 18 September 2027, 10:00 UTC.
    private nonisolated static let now = Date(timeIntervalSince1970: 1_821_175_200)

    private struct OpenFailed: LocalizedError {
        var errorDescription: String? { "meeting.json is unreadable" }
    }

    @MainActor
    private final class Harness {
        /// The content for a request; replaced to change what the next build gives.
        var build: (GraphRequest) -> GraphContent
        var requests: [GraphRequest] = []
        /// The page as each build found it.
        var duringBuilds: [(playID: Int, stack: [String], anchor: GraphModel.Panel?)] = []
        var reconciled = false
        var reconciles = 0
        var opened: [UUID] = []
        var openFails = false
        var searched: [String] = []
        var settingsOpened = 0
        /// `config.json` as the switches' writes leave it.
        var config = Config()
        var saves = 0

        lazy var model: GraphModel = GraphModel(deps: GraphModel.Dependencies(
            content: { @MainActor [unowned self] request in
                duringBuilds.append((model.playID, model.stack, model.anchor))
                requests.append(request)
                return build(request)
            },
            reconcile: { @MainActor [unowned self] in
                reconciles += 1
                return reconciled
            },
            openMeeting: { [unowned self] id in
                if openFails { throw OpenFailed() }
                opened.append(id)
            },
            search: { [unowned self] in searched.append($0) },
            openMeetingsSettings: { [unowned self] in settingsOpened += 1 },
            save: { [unowned self] change in
                saves += 1
                change(&config)
            }
        ))

        init(_ build: @escaping (GraphRequest) -> GraphContent = { GraphModelTests.content(for: $0) }) {
            self.build = build
        }
    }

    // MARK: - Fixtures

    private static let orla = "name:orla"
    private static let bram = "name:bram"

    private nonisolated static func facet(
        day: Int, people: [String] = [], project: String? = nil, tags: [String] = [], awaitsFiling: Bool = false
    ) -> MeetingFacet {
        MeetingFacet(
            id: UUID(), start: now.addingTimeInterval(Double(day) * 86_400), duration: 1_800, title: "Weekly sync",
            speakers: people.enumerated().map { SpeakerRef(id: $0 + 1, name: $1, isUser: false, person: nil) },
            project: project, tags: tags, awaitsFiling: awaitsFiling
        )
    }

    /// Orla in three meetings, Bram in two, the Harbour app project and the roadmap tag.
    private nonisolated static let library = [
        facet(day: -1, people: ["Orla", "Bram"], project: "Harbour app", tags: ["roadmap"]),
        facet(day: -2, people: ["Orla"], tags: ["roadmap"]),
        facet(day: -3, people: ["Orla", "Bram"]),
    ]

    private nonisolated static func content(
        for request: GraphRequest, facets: [MeetingFacet] = library, movers: MoverList? = nil,
        cloud: WordCloud? = nil, awaitingFiling: Int = 0
    ) -> GraphContent {
        GraphContent(
            request: request,
            graph: MeetingGraph.build(facets, people: PersonIndex(people: []), kinds: request.kinds),
            movers: movers, cloud: cloud, awaitingFiling: awaitingFiling
        )
    }

    /// The model follows `apply`'s rebuild on its own task; this yields until it has.
    private func until(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<1_000 where !condition() { await Task.yield() }
    }

    // MARK: - Reload and return

    @Test func nothingIsShownUntilTheFirstBuild() {
        #expect(Harness().model.state == nil)
    }

    @Test func anOpeningClearsTheStackAndTheAnchorAndReplays() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)
        model.push(Self.orla)
        model.anchor = .words
        model.hovered = Self.bram

        await model.reload(replay: true)

        #expect(model.playID == 2)
        #expect(model.stack.isEmpty)
        #expect(model.focus == nil)
        #expect(model.anchor == nil)
        #expect(model.hovered == nil)
        // Before the first suspension, so the build never restores a stale place.
        #expect(harness.duringBuilds.last?.playID == 2)
        #expect(harness.duringBuilds.last?.stack == [])
        #expect(harness.duringBuilds.last?.anchor == nil)
    }

    @Test func aReturnKeepsTheStackAndTheAnchor() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)
        model.push(Self.orla)
        model.anchor = .movers

        await model.reload(replay: false)

        #expect(model.playID == 1)
        #expect(model.stack == [Self.orla])
        #expect(model.focus?.centre.id == Self.orla)
        #expect(model.anchor == .movers)
    }

    @Test func aReconcileThatChangedRowsBuildsAgainWithoutReplaying() async {
        let harness = Harness()
        harness.reconciled = true
        var builds = 0
        harness.build = { request in
            builds += 1
            return Self.content(for: request, facets: builds == 1 ? [Self.library[0]] : Self.library)
        }

        await harness.model.reload(replay: true)

        #expect(harness.requests.count == 2)
        #expect(harness.reconciles == 1)
        #expect(harness.model.content?.graph.meetingCount == 3)
        #expect(harness.model.playID == 1)
    }

    @Test func aReconcileThatChangedNothingBuildsOnce() async {
        let harness = Harness()

        await harness.model.reload(replay: false)

        #expect(harness.requests.count == 1)
        #expect(harness.model.playID == 0)
    }

    // MARK: - The focus stack

    @Test func pushingWalksAndBackStepsToTheWholeView() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)
        #expect(model.backLabel == nil)
        #expect(model.whole.nodes.count == 4)

        model.push(Self.orla)
        #expect(model.focus?.centre.id == Self.orla)
        #expect(model.backLabel == "All")

        model.push("tag:roadmap")
        #expect(model.stack == [Self.orla, "tag:roadmap"])
        #expect(model.backLabel == "Orla")

        // The centre again, or a node not in the graph, changes nothing.
        model.push("tag:roadmap")
        model.push("tag:nowhere")
        #expect(model.stack == [Self.orla, "tag:roadmap"])

        #expect(model.back())
        #expect(model.focus?.centre.id == Self.orla)
        #expect(model.back())
        #expect(model.focus == nil)
        #expect(model.backLabel == nil)
        // Esc in the whole view is left to the window.
        #expect(!model.back())
    }

    @Test func entriesNoLongerInTheGraphArePruned() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)
        model.push(Self.orla)
        model.push(Self.bram)
        model.push("tag:roadmap")

        // Bram's meetings were deleted.
        harness.build = { Self.content(for: $0, facets: [Self.library[1]]) }
        await model.reload(replay: false)

        #expect(model.stack == [Self.orla, "tag:roadmap"])
        #expect(model.focus?.centre.id == "tag:roadmap")
        #expect(model.backLabel == "Orla")
    }

    @Test func aKindsChangeThatHidesTheFocusPopsToTheWholeView() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)
        model.push("tag:roadmap")

        await model.setKinds(.people)

        #expect(model.stack.isEmpty)
        #expect(model.focus == nil)
        #expect(harness.requests.last?.kinds == .people)
    }

    // MARK: - Clicks

    @Test func aMoverOfAHiddenKindSwitchesToBothAndFocusesIt() async {
        let harness = Harness()
        let model = harness.model
        await model.setKinds(.people)
        await model.reload(replay: true)
        let mover = Mover(id: "tag:roadmap", kind: .tag, name: "roadmap", share: 0.6, shareBefore: 0.1)

        await model.open(mover)

        #expect(model.kinds == .both)
        #expect(harness.config.graphNodes == "both")
        #expect(model.stack == ["tag:roadmap"])
        #expect(model.focus?.centre.id == "tag:roadmap")
        #expect(model.anchor == .graph)
    }

    @Test func aMoverOfAShownKindFocusesItWithoutABuild() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)
        model.push("tag:roadmap")
        let builds = harness.requests.count

        await model.open(Mover(id: Self.bram, kind: .person, name: "Bram", share: 0.5, shareBefore: 0.1))

        #expect(harness.requests.count == builds)
        #expect(model.stack == [Self.bram])
    }

    @Test func aMeetingOpens() async {
        let harness = Harness()
        let id = UUID()
        await harness.model.reload(replay: true)

        await harness.model.open(meeting: id)

        #expect(harness.opened == [id])
        #expect(harness.requests.count == 1)
    }

    @Test func aMeetingThatFailsToOpenIsLoggedAndTheContentRebuilt() async {
        let harness = Harness()
        harness.openFails = true
        let id = UUID()
        await harness.model.reload(replay: true)
        let sink = MessageSink()

        await logging(to: sink) { await harness.model.open(meeting: id) }

        #expect(harness.requests.count == 2)
        #expect(harness.model.playID == 1)
        #expect(sink.messages == ["graph: meeting \(id.uuidString) not opened: meeting.json is unreadable"])
    }

    @Test func aWordBecomesTheSearch() {
        let harness = Harness()

        harness.model.search("harbour")

        #expect(harness.searched == ["harbour"])
    }

    @Test func thePointerOpensSettingsMeetings() {
        let harness = Harness()

        harness.model.openMeetingsSettings()

        #expect(harness.settingsOpened == 1)
    }

    // MARK: - Switches

    @Test func switchesWriteTheirKeyAndBuildForTheNewChoice() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)

        await model.setRange(.last90Days)
        await model.setKinds(.topics)
        await model.setCloudWords(70)
        model.setDimensions(.three)

        #expect(harness.config.graphRange == "90d")
        #expect(harness.config.graphNodes == "topics")
        #expect(harness.config.graphCloudWords == 70)
        #expect(harness.config.graphView == "3d")
        #expect(harness.requests.last == GraphRequest(range: .last90Days, kinds: .topics, cloudWords: 70))
        #expect(model.content?.request == harness.requests.last)
        #expect(harness.requests.count == 4)
    }

    @Test func theSameChoiceWritesAndBuildsNothing() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)

        await model.setRange(.all)
        await model.setKinds(.both)
        await model.setCloudWords(40)
        model.setDimensions(.two)

        #expect(harness.saves == 0)
        #expect(harness.requests.count == 1)
    }

    @Test func theStepperStaysWithin20And100() async {
        let harness = Harness()

        await harness.model.setCloudWords(140)
        #expect(harness.model.cloudWords == 100)
        await harness.model.setCloudWords(10)
        #expect(harness.model.cloudWords == 20)
    }

    @Test func applyTakesTheChoicesConfigHolds() async {
        let harness = Harness()
        let model = harness.model
        var config = Config()
        config.graphRange = "12m"
        config.graphNodes = "people"
        config.graphView = "3d"
        config.graphCloudWords = 60

        model.apply(config)

        #expect(model.range == .last12Months)
        #expect(model.kinds == .people)
        #expect(model.dimensions == .three)
        #expect(model.cloudWords == 60)
        #expect(harness.saves == 0)
        // Nothing is shown yet, so nothing is built.
        #expect(harness.requests.isEmpty)
    }

    @Test func applyOfAnotherChoiceRebuildsTheShownContent() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)
        var config = Config()
        config.graphRange = "90d"

        model.apply(config)
        await until { model.content?.request.range == .last90Days }

        #expect(model.content?.request == GraphRequest(range: .last90Days, kinds: .both, cloudWords: 40))
        #expect(harness.saves == 0)
    }

    @Test func aStaleBuildIsNotShown() async {
        let harness = Harness()
        let model = harness.model
        await model.reload(replay: true)
        let shown = model.content

        model.show(Self.content(for: GraphRequest(range: .last90Days, kinds: .both, cloudWords: 40)))

        #expect(model.content == shown)
    }

    // MARK: - States

    @Test func noCountedMeetingShowsTheEmptyState() async {
        let harness = Harness { Self.content(for: $0, facets: []) }

        await harness.model.reload(replay: true)

        #expect(harness.model.state == .empty)
    }

    @Test func meetingsShowTheGraph() async {
        let harness = Harness()

        await harness.model.reload(replay: true)

        #expect(harness.model.state == .graph)
        #expect(harness.model.graphHint == nil)
    }

    @Test func fewerThanTwoNodesGiveTheHintForTheKinds() async {
        let harness = Harness { Self.content(for: $0, facets: [Self.facet(day: -1, people: ["Orla"])]) }
        let model = harness.model

        await model.reload(replay: true)
        #expect(model.state == .graph)
        #expect(model.graphHint == "People appear once speakers in your meetings have names.")

        await model.setKinds(.people)
        #expect(model.graphHint == "People appear once speakers in your meetings have names.")

        await model.setKinds(.topics)
        #expect(model.graphHint == "Topics appear once meetings carry a project or tags.")
    }

    @Test func noCloudGivesItsHint() async throws {
        let harness = Harness()
        await harness.model.reload(replay: true)
        #expect(harness.model.cloudHint == "Not enough words yet. The cloud appears after five meetings in this range.")

        let words = (0..<30).map { "term\($0)" }
        let entry = WordEntry(
            computed: Self.now, language: "en", nouns: true,
            words: Dictionary(uniqueKeysWithValues: words.map { ($0, 1) }), topics: []
        )
        let cloud = try #require(WordCloud.build(entries: Array(repeating: entry, count: 5), excluding: [], limit: 40))
        harness.build = { Self.content(for: $0, cloud: cloud) }
        await harness.model.reload(replay: false)
        #expect(harness.model.cloudHint == nil)
    }

    @Test func thePointerShowsWhileMeetingsAwaitFiling() async {
        let harness = Harness()
        await harness.model.reload(replay: true)
        #expect(harness.model.pointer == nil)

        harness.build = { Self.content(for: $0, awaitingFiling: 1) }
        await harness.model.reload(replay: false)
        #expect(harness.model.pointer == "1 older meeting has no project or tags, so topics are thin.")

        harness.build = { Self.content(for: $0, awaitingFiling: 7) }
        await harness.model.reload(replay: false)
        #expect(harness.model.pointer == "7 older meetings have no project or tags, so topics are thin.")
    }

    @Test func anEmptyMoverListIsNotShown() async {
        let harness = Harness { Self.content(for: $0, movers: MoverList(rising: [], fading: [])) }

        await harness.model.reload(replay: true)

        #expect(harness.model.movers == nil)
    }
}
