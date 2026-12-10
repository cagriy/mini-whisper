import Foundation
import MWConfig
import MWGraph
import MWMeetings
import MWStats
import MWSupport
import MWVoices

/// The switches a build depends on.
struct GraphRequest: Equatable, Sendable {
    var range: GraphRange = .all
    var kinds: NodeKinds = .both
    /// The cloud's N.
    var cloudWords = 40
}

/// What the Graph page shows, built for one request.
struct GraphContent: Equatable, Sendable {
    let request: GraphRequest
    /// The counted meetings in the range, with the request's kinds.
    let graph: MeetingGraph
    /// Over every counted meeting, whatever the range and kinds (R15); nil when a window is short.
    let movers: MoverList?
    /// Nil below the cloud's threshold (R19).
    let cloud: WordCloud?
    /// Kept meetings awaiting Tag older meetings (R14's pointer).
    let awaitingFiling: Int
    /// The counted meetings in the range by id, for the focus list.
    var meetings: [UUID: MeetingFacet] = [:]
}

/// Facets by meeting id, each with the file date it was read at; in memory only (design §5 Data
/// model). A facet is read again once its meeting's files are newer.
actor FacetCache {
    private var held: [UUID: (modified: Date, facet: MeetingFacet?)] = [:]

    /// The facets of `entries`, in their order. An unreadable meeting is left out and read again next
    /// time; ids no longer among `entries` leave the cache.
    func facets(of entries: [IndexEntry], in source: any MeetingSource) -> [MeetingFacet] {
        var kept: [UUID: (modified: Date, facet: MeetingFacet?)] = [:]
        var facets: [MeetingFacet] = []
        for entry in entries {
            let modified = source.modified(entry.id)
            if let modified, let cached = held[entry.id], cached.modified == modified {
                kept[entry.id] = cached
                if let facet = cached.facet { facets.append(facet) }
                continue
            }
            do {
                let facet = MeetingFacet(meeting: try source.meeting(entry.id))
                if let modified { kept[entry.id] = (modified, facet) }
                if let facet { facets.append(facet) }
            } catch {
                Log.stats.warning("graph: meeting \(entry.id.uuidString) not read: \(AnyError(error).description)")
            }
        }
        held = kept
        return facets
    }
}

/// Gathers facets, people, word entries and the names the cloud leaves out, and builds the page's
/// content, all off the main actor (design §5 Control flow › Building the content, R36).
struct GraphSource: Sendable {
    let meetings: any MeetingSource
    let people: @Sendable () async -> [Person]
    let config: ConfigStore
    let words: WordCache
    var now: @Sendable () -> Date = { Date() }
    var calendar: @Sendable () -> Calendar = { .current }
    let cache = FacetCache()

    func content(_ request: GraphRequest) async -> GraphContent {
        await Task.detached(priority: .userInitiated) { [self] in await build(request) }.value
    }

    /// The build `content(_:)` runs detached; called directly, it keeps the caller's task-local log sinks.
    func build(_ request: GraphRequest) async -> GraphContent {
        let started = ContinuousClock.now
        let entries: [IndexEntry]
        do {
            entries = try meetings.keptMeetings()
        } catch {
            Log.stats.warning("graph: index.json not read: \(AnyError(error).description)")
            entries = []
        }
        let facets = await cache.facets(of: entries, in: meetings)
        let people = await people()
        let index = PersonIndex(people: people)
        let now = now()
        let calendar = calendar()

        let inRange = MeetingFacet.counted(facets, in: request.range, now: now, calendar: calendar)
        let graph = MeetingGraph.build(inRange, people: index, kinds: request.kinds)
        let movers = Movers.compute(
            MeetingFacet.counted(facets, in: .all, now: now, calendar: calendar),
            people: index, now: now, calendar: calendar
        )
        let config = await config.load()
        // Raw names: the cloud splits and folds them.
        let names = facets.flatMap { $0.speakers.map(\.name) } + people.map(\.name)
            + [config.meetingUserName].compactMap { $0 } + config.meetingUserNameAliases
        let entriesByID = await words.entries()
        let cloud = WordCloud.build(
            entries: inRange.compactMap { entriesByID[$0.id] }, excluding: names, limit: request.cloudWords
        )

        let peopleNodes = graph.nodes.count { $0.kind == .person }
        let elapsed = Int((ContinuousClock.now - started) / .milliseconds(1))
        Log.stats.info(
            "graph: \(graph.meetingCount) meetings, \(peopleNodes) people, \(graph.nodes.count - peopleNodes) topics, "
                + "\(graph.links.count) links, \(elapsed) ms"
        )
        return GraphContent(
            request: request, graph: graph, movers: movers, cloud: cloud,
            awaitingFiling: facets.count(where: \.awaitsFiling),
            meetings: Dictionary(inRange.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        )
    }
}
