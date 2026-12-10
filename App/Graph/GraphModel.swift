import Foundation
import MWConfig
import MWGraph
import MWStats
import MWSupport
import Observation

/// The Graph page's state (design §5 Architecture, Control flow): the content, the four switches, the
/// focus stack, the hovered node, the play token and the scroll anchor.
@MainActor
@Observable
final class GraphModel {
    struct Dependencies {
        /// Built off the main actor.
        var content: @Sendable (GraphRequest) async -> GraphContent
        /// One pass, or the one under way; true when anything changed.
        var reconcile: @Sendable () async -> Bool
        /// Throws when the meeting cannot be opened, as once it is deleted.
        var openMeeting: @MainActor (UUID) async throws -> Void
        /// Makes the word the search query.
        var search: @MainActor (String) -> Void
        /// Settings › Meetings, where Tag older meetings is.
        var openMeetingsSettings: @MainActor () -> Void
        /// Writes a switch to `config.json`; `apply` confirms it.
        var save: @MainActor (@escaping @Sendable (inout Config) -> Void) -> Void
    }

    enum State: Equatable {
        /// No counted meeting in the range.
        case empty
        case graph
    }

    /// In page order.
    enum Panel: Hashable, CaseIterable {
        case graph, movers, words
    }

    enum Dimensions: String, CaseIterable {
        case two = "2d", three = "3d"
    }

    private(set) var content: GraphContent?
    private(set) var range = GraphRange.all
    private(set) var kinds = NodeKinds.both
    private(set) var dimensions = Dimensions.two
    private(set) var cloudWords = 40
    /// Node ids, the centre last; empty is the whole view.
    private(set) var stack: [String] = []
    /// The top of the stack's focus view.
    private(set) var focus: GraphFocus?
    /// The whole view's cut.
    private(set) var whole: (nodes: [GraphNode], links: [GraphLink]) = ([], [])
    /// A new value plays the graph's opening: every opening but a return.
    private(set) var playID = 0
    var hovered: String?
    /// The panel at the top of the scroll view; nil is the top of the page.
    var anchor: Panel?
    /// The canvas's picture, kept with the page's state so a return finds it as it was left (R3).
    var scene = GraphScene()
    /// The `playID` whose opening the canvas has played.
    var played = 0
    /// The `playID` whose words have faded in.
    var wordsPlayed = 0

    @ObservationIgnored private let deps: Dependencies

    init(deps: Dependencies) {
        self.deps = deps
    }

    private var request: GraphRequest {
        GraphRequest(range: range, kinds: kinds, cloudWords: cloudWords)
    }

    /// Nil until the first content is built.
    var state: State? {
        content.map { $0.graph.meetingCount == 0 ? .empty : .graph }
    }

    /// "All" from the first node, then the previous node's name; nil in the whole view.
    var backLabel: String? {
        guard !stack.isEmpty else { return nil }
        guard stack.count > 1 else { return "All" }
        return node(stack[stack.count - 2])?.name
    }

    /// The line in place of the graph when it has fewer than two nodes.
    var graphHint: String? {
        guard let content, content.graph.nodes.count < 2 else { return nil }
        return content.request.kinds == .topics
            ? "Topics appear once meetings carry a project or tags."
            : "People appear once speakers in your meetings have names."
    }

    var cloudHint: String? {
        guard let content, content.cloud == nil else { return nil }
        return "Not enough words yet. The cloud appears after five meetings in this range."
    }

    /// R14's line pointing to Tag older meetings.
    var pointer: String? {
        guard let count = content?.awaitingFiling, count > 0 else { return nil }
        return count == 1
            ? "1 older meeting has no project or tags, so topics are thin."
            : "\(count) older meetings have no project or tags, so topics are thin."
    }

    /// Nil when the panel is not drawn.
    var movers: MoverList? {
        content?.movers.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Shows the content, then reconciles and shows it again if anything changed. An opening that is
    /// not a return first starts over in the whole view at the top; the redraw after a reconcile
    /// plays nothing (R3).
    func reload(replay: Bool) async {
        // Before the first suspension, so a page built for this opening never restores a stale place.
        if replay { startOver() }
        await rebuild()
        guard await deps.reconcile() else { return }
        await rebuild()
    }

    /// Shows `content` unless a switch has changed since it was asked for. Stack entries no longer
    /// in the graph are dropped.
    func show(_ content: GraphContent) {
        guard content.request == request else { return }
        self.content = content
        whole = GraphCut.whole(content.graph, kinds: content.request.kinds)
        let present = Set(content.graph.nodes.map(\.id))
        stack = stack.filter(present.contains).reduce(into: []) { kept, id in
            if kept.last != id { kept.append(id) }
        }
        refocus()
    }

    /// A click on a node other than the centre.
    func push(_ id: String) {
        guard id != stack.last, node(id) != nil else { return }
        stack.append(id)
        refocus()
    }

    /// The Back pill or Esc; false in the whole view, where Esc is the window's.
    @discardableResult
    func back() -> Bool {
        guard !stack.isEmpty else { return false }
        stack.removeLast()
        refocus()
        return true
    }

    /// A Rising and fading row: its node's focus, with Both shown when its kind is hidden (R17).
    func open(_ mover: Mover) async {
        if kinds.shows(mover.kind) {
            guard node(mover.id) != nil else { return }
            stack = [mover.id]
            refocus()
        } else {
            // The rebuild drops the entry should the node be gone.
            stack = [mover.id]
            await setKinds(.both)
        }
        anchor = .graph
    }

    /// A focus-list row (R11). A meeting deleted meanwhile fails to open; the content is rebuilt.
    func open(meeting id: UUID) async {
        do {
            try await deps.openMeeting(id)
        } catch {
            Log.stats.warning("graph: meeting \(id.uuidString) not opened: \(AnyError(error).description)")
            await rebuild()
        }
    }

    /// A cloud word (R21).
    func search(_ word: String) {
        deps.search(word)
    }

    /// The pointer's pill.
    func openMeetingsSettings() {
        deps.openMeetingsSettings()
    }

    func setRange(_ range: GraphRange) async {
        guard range != self.range else { return }
        self.range = range
        deps.save { $0.graphRange = range.rawValue }
        await rebuild()
    }

    func setKinds(_ kinds: NodeKinds) async {
        guard kinds != self.kinds else { return }
        self.kinds = kinds
        deps.save { $0.graphNodes = kinds.rawValue }
        await rebuild()
    }

    /// Kept within `Config.graphCloudWordsRange`.
    func setCloudWords(_ count: Int) async {
        let range = Config.graphCloudWordsRange
        let count = min(max(count, range.lowerBound), range.upperBound)
        guard count != cloudWords else { return }
        cloudWords = count
        deps.save { $0.graphCloudWords = count }
        await rebuild()
    }

    func setDimensions(_ dimensions: Dimensions) {
        guard dimensions != self.dimensions else { return }
        self.dimensions = dimensions
        deps.save { $0.graphView = dimensions.rawValue }
    }

    /// The switches as `config.json` holds them. Shown content built for other switches is rebuilt.
    func apply(_ config: Config) {
        range = GraphRange(rawValue: config.graphRange) ?? .all
        kinds = NodeKinds(rawValue: config.graphNodes) ?? .both
        dimensions = Dimensions(rawValue: config.graphView) ?? .two
        cloudWords = config.graphCloudWords
        if let content, content.request != request {
            Task { await rebuild() }
        }
    }

    private func rebuild() async {
        show(await deps.content(request))
    }

    private func refocus() {
        focus = stack.last.flatMap { centre in content.flatMap { GraphFocus($0.graph, centre: centre) } }
    }

    private func node(_ id: String) -> GraphNode? {
        content?.graph.nodes.first { $0.id == id }
    }

    private func startOver() {
        playID += 1
        stack = []
        focus = nil
        hovered = nil
        anchor = nil
    }
}
