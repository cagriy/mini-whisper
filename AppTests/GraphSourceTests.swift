import Foundation
import MWConfig
import MWGraph
import MWMeetings
import MWStats
import MWVoices
import Testing
@testable import MiniWhisper

/// The Graph page's content as the app gathers it: facets read once a file date, people, word entries
/// and the names the cloud leaves out (design §5 Control flow › Building the content).
@Suite(.timeLimit(.minutes(1))) struct GraphSourceTests {
    /// Saturday 18 September 2027, 10:00 UTC.
    private static let now = Date(timeIntervalSince1970: 1_821_175_200)

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func day(_ offset: Int) -> Date {
        now.addingTimeInterval(Double(offset) * 86_400)
    }

    /// Kept meetings in memory, each with a file date; counts the `meeting.json` reads.
    private final class Library: MeetingSource, @unchecked Sendable {
        private let lock = NSLock()
        private var held: [Meeting]
        private var dates: [UUID: Date] = [:]
        private var reads = 0
        var unreadable: Set<UUID> = []
        var indexFails = false

        init(_ meetings: [Meeting]) {
            held = meetings
            for meeting in meetings { dates[meeting.id] = GraphSourceTests.day(-400) }
        }

        var readCount: Int { lock.withLock { reads } }

        func replace(_ meeting: Meeting, modified: Date) {
            lock.withLock {
                held.removeAll { $0.id == meeting.id }
                held.append(meeting)
                dates[meeting.id] = modified
            }
        }

        func remove(_ id: UUID) {
            lock.withLock { held.removeAll { $0.id == id } }
        }

        func index() throws -> [IndexEntry] {
            try lock.withLock {
                guard !indexFails else { throw CocoaError(.fileReadCorruptFile) }
                return held.sorted { $0.startedAt > $1.startedAt }.map { meeting in
                    IndexEntry(
                        id: meeting.id, title: meeting.title, startedAt: meeting.startedAt, endedAt: meeting.endedAt,
                        duration: meeting.durationSeconds, mode: meeting.mode, app: meeting.app,
                        engine: meeting.engine, speakerCount: meeting.speakers.count, costUSD: 0,
                        hasSummary: meeting.summary != nil, audioBytes: 0, excerpt: "", test: meeting.test
                    )
                }
            }
        }

        func load(_ id: UUID) throws -> LoadedMeeting {
            LoadedMeeting(meeting: try meeting(id))
        }

        func meeting(_ id: UUID) throws -> Meeting {
            try lock.withLock {
                reads += 1
                guard !unreadable.contains(id), let meeting = held.first(where: { $0.id == id }) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                return meeting
            }
        }

        func modified(_ id: UUID) -> Date? {
            lock.withLock { dates[id] }
        }
    }

    private static func meeting(
        _ id: UUID = UUID(), day offset: Int, duration: Double = 1_800, speakers: [SpeakerLabel] = [],
        project: String? = nil, tags: [String] = [], summarised: Bool = false
    ) -> Meeting {
        let start = day(offset)
        var meeting = Meeting(
            id: id, title: "Weekly sync", startedAt: start, endedAt: start.addingTimeInterval(duration),
            durationSeconds: duration, mode: .remote, app: "Zoom", engine: .speechmaticsStandard,
            userName: "Wren", speakers: speakers,
            summary: summarised
                ? Summary(text: "## Plan\nShip it.", model: "claude-sonnet-5-5", createdAt: start, inputTokens: 1,
                          outputTokens: 1, costUSD: 0)
                : nil
        )
        meeting.updateFiling(MeetingFiling(project: project, tags: tags))
        return meeting
    }

    private static func speaker(_ name: String, id: Int = 1, person: UUID? = nil) -> SpeakerLabel {
        SpeakerLabel(id: id, name: name, isUser: false, person: person)
    }

    private static func entry(_ words: [String]) -> WordEntry {
        WordEntry(
            computed: now, language: "en", nouns: true,
            words: Dictionary(uniqueKeysWithValues: words.map { ($0, 1) }), topics: []
        )
    }

    /// A source over `library` in a temp directory, with its word cache and config.
    private struct Fixture {
        let directory: URL
        let library: Library
        let config: ConfigStore
        let words: WordCache
        let source: GraphSource

        init(_ library: Library, people: [Person] = []) {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("mw-graph-\(UUID().uuidString)", isDirectory: true)
            self.library = library
            config = ConfigStore(directory: directory)
            words = WordCache(url: directory.appendingPathComponent("word-counts.json"))
            let now = GraphSourceTests.now
            let calendar = GraphSourceTests.calendar
            source = GraphSource(
                meetings: library, people: { people }, config: config, words: words,
                now: { now }, calendar: { calendar }
            )
        }

        func content(range: GraphRange = .all, kinds: NodeKinds = .both, words: Int = 100) async -> GraphContent {
            await source.content(GraphRequest(range: range, kinds: kinds, cloudWords: words))
        }

        /// The same build on the caller's task, which a detached task would leave without the
        /// test's log sinks.
        func built() async -> GraphContent {
            await source.build(GraphRequest(cloudWords: 100))
        }

        func remove() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    // MARK: - The facet cache

    @Test func aCachedFacetIsReusedWhileItsFileDateHoldsAndReReadWhenNewer() async {
        let changing = UUID()
        let library = Library([
            Self.meeting(changing, day: -2, tags: ["roadmap"]), Self.meeting(day: -3, tags: ["roadmap"]),
        ])
        let fixture = Fixture(library)
        defer { fixture.remove() }

        _ = await fixture.content()
        #expect(library.readCount == 2)
        _ = await fixture.content(range: .last90Days)
        #expect(library.readCount == 2)

        library.replace(Self.meeting(changing, day: -2, tags: ["pricing"]), modified: Self.day(-1))
        let content = await fixture.content()

        #expect(library.readCount == 3)
        #expect(content.graph.nodes.map(\.id).sorted() == ["tag:pricing", "tag:roadmap"])
    }

    @Test func anIdGoneFromTheIndexLeavesTheCache() async {
        let leaving = Self.meeting(day: -2, tags: ["roadmap"])
        let library = Library([leaving, Self.meeting(day: -3)])
        let fixture = Fixture(library)
        defer { fixture.remove() }
        _ = await fixture.content()

        library.remove(leaving.id)
        let without = await fixture.content()
        library.replace(leaving, modified: Self.day(-400))
        _ = await fixture.content()

        #expect(without.graph.meetingCount == 1)
        // Back in the index with the same file date, it is read again.
        #expect(library.readCount == 3)
    }

    @Test func anUnreadableMeetingIsSkipped() async {
        let broken = UUID()
        let library = Library([Self.meeting(broken, day: -2, tags: ["roadmap"]), Self.meeting(day: -3, tags: ["hiring"])])
        library.unreadable = [broken]
        let fixture = Fixture(library)
        defer { fixture.remove() }
        let sink = MessageSink()
        var content: GraphContent?

        await logging(to: sink) { content = await fixture.built() }

        #expect(content?.graph.meetingCount == 1)
        #expect(content?.graph.nodes.map(\.id) == ["tag:hiring"])
        #expect(sink.messages.contains { $0.hasPrefix("graph: meeting \(broken.uuidString) not read: ") })
    }

    @Test func anUnreadableIndexGivesTheEmptyContent() async {
        let library = Library([Self.meeting(day: -2, tags: ["roadmap"])])
        library.indexFails = true
        let fixture = Fixture(library)
        defer { fixture.remove() }
        let sink = MessageSink()
        var content: GraphContent?

        await logging(to: sink) { content = await fixture.built() }

        #expect(content?.graph.meetingCount == 0)
        #expect(content?.graph.nodes.isEmpty == true)
        #expect(content?.movers == nil)
        #expect(content?.cloud == nil)
        #expect(content?.awaitingFiling == 0)
        #expect(sink.messages.contains { $0.hasPrefix("graph: index.json not read: ") })
    }

    // MARK: - Range, movers and the cloud

    @Test func theRangeLimitsTheGraphAndTheCloudButNotTheMovers() async throws {
        // Five meetings in each 30-day window, harbour in the recent five and quay in the earlier;
        // one more 200 days ago.
        let recent = (1...5).map { Self.meeting(day: -$0, tags: ["harbour"]) }
        let earlier = (31...35).map { Self.meeting(day: -$0, tags: ["quay"]) }
        let old = Self.meeting(day: -200, tags: ["anchor"])
        let library = Library(recent + earlier + [old])
        let fixture = Fixture(library)
        defer { fixture.remove() }
        let shared = (0..<35).map { "term\($0)" }
        for meeting in recent + earlier { await fixture.words.set(Self.entry(shared), for: meeting.id) }
        await fixture.words.set(Self.entry(shared + ["bygone"]), for: old.id)

        let all = await fixture.content()
        let ninety = await fixture.content(range: .last90Days)

        #expect(all.graph.nodes.map(\.id).contains("tag:anchor"))
        #expect(!ninety.graph.nodes.map(\.id).contains("tag:anchor"))
        #expect(ninety.graph.meetingCount == 10)
        #expect(all.cloud?.terms.contains { $0.term == "bygone" } == true)
        #expect(ninety.cloud?.terms.contains { $0.term == "bygone" } == false)
        let movers = try #require(ninety.movers)
        #expect(movers.rising.map(\.id) == ["tag:harbour"])
        #expect(movers.fading.map(\.id) == ["tag:quay"])
        #expect(all.movers == ninety.movers)
    }

    @Test func theContentCarriesTheCountedMeetingsInTheRangeForTheFocusList() async throws {
        let recent = Self.meeting(day: -3, tags: ["harbour"])
        let old = Self.meeting(day: -200, tags: ["anchor"])
        let fixture = Fixture(Library([recent, old]))
        defer { fixture.remove() }

        let ninety = await fixture.content(range: .last90Days)

        #expect(Set(ninety.meetings.keys) == [recent.id])
        #expect(ninety.meetings[recent.id] == MeetingFacet(meeting: recent))
        #expect(Set(await fixture.content().meetings.keys) == [recent.id, old.id])
    }

    @Test func theCloudLeavesOutSpeakersPeopleAndTheUsersNames() async throws {
        let bram = UUID()
        let meetings = (1...5).map { Self.meeting(day: -$0, speakers: [Self.speaker("Orla Finch")]) }
        let library = Library(meetings)
        let fixture = Fixture(library, people: [
            Person(id: bram, name: "Bram Ostrander", isUser: false, createdAt: Self.day(-400), aliases: []),
        ])
        defer { fixture.remove() }
        try await fixture.config.update {
            $0.meetingUserName = "Wren"
            $0.meetingUserNameAliases = ["Skipper"]
        }
        let names = ["orla", "finch", "bram", "ostrander", "wren", "skipper"]
        let filler = (0..<32).map { "filler\($0)" }
        for meeting in meetings { await fixture.words.set(Self.entry(filler + names), for: meeting.id) }

        let terms = try #require(await fixture.content().cloud).terms.map(\.term)

        #expect(terms.count == 32)
        #expect(Set(terms).isDisjoint(with: names))
    }

    @Test func thePointerCountsTheMeetingsAwaitingFiling() async {
        let library = Library([
            Self.meeting(day: -1, summarised: true), Self.meeting(day: -2, summarised: true),
            Self.meeting(day: -3, tags: ["roadmap"], summarised: true), Self.meeting(day: -4),
        ])
        let fixture = Fixture(library)
        defer { fixture.remove() }

        #expect(await fixture.content().awaitingFiling == 2)
    }

    @Test func theContentCarriesItsRequest() async {
        let fixture = Fixture(Library([]))
        defer { fixture.remove() }
        let request = GraphRequest(range: .last12Months, kinds: .topics, cloudWords: 60)

        #expect(await fixture.source.content(request).request == request)
    }

    // MARK: - Logs

    @Test func theGraphLineCarriesCountsOnly() async {
        let orla = UUID()
        let library = Library([
            Self.meeting(day: -1, speakers: [Self.speaker("Orla", person: orla)], project: "Harbour app", tags: ["roadmap"]),
            Self.meeting(day: -2, speakers: [Self.speaker("Orla", person: orla)]),
            Self.meeting(day: -3, duration: 30, tags: ["secret"]),
        ])
        let fixture = Fixture(library, people: [
            Person(id: orla, name: "Orla", isUser: false, createdAt: Self.day(-400), aliases: []),
        ])
        defer { fixture.remove() }
        let sink = MessageSink()

        await logging(to: sink) { _ = await fixture.built() }

        let line = sink.messages.first { $0.hasPrefix("graph: ") }
        #expect(line?.hasPrefix("graph: 2 meetings, 1 people, 2 topics, 3 links, ") == true)
        #expect(line?.hasSuffix(" ms") == true)
        for name in ["Orla", "Harbour", "harbour", "roadmap", "secret", "Weekly"] {
            #expect(!sink.messages.joined().contains(name), "\(name)")
        }
    }
}
