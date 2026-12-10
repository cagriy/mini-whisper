import Foundation
import MWMeetingPipeline
import MWUsage
import Observation

/// Settings › Meetings' Tag older meetings row (design §5 Interfaces › Settings, Control flow ›
/// Tag older meetings; R25–R28). A run starts only from the dialog's confirm, which states what is
/// sent and the estimate first. Leaving Settings does not stop it.
@MainActor
@Observable
final class BackfillModel {
    struct Dependencies {
        /// Candidates, the unsummarised count and the estimate, read off the main actor.
        var survey: @Sendable () async -> BackfillSurvey = {
            BackfillSurvey(candidates: [], unsummarised: 0, estimateUSD: 0)
        }
        /// One run; cancelling the task that awaits it stops it.
        var run: @Sendable (_ progress: @escaping @Sendable (_ done: Int, _ total: Int) async -> Void) async
            -> BackfillResult = { _ in BackfillResult(total: 0, tagged: 0, skipped: 0, stopped: nil, cancelled: false) }
        /// Meetings were amended: the list and the results follow.
        var changed: @MainActor () -> Void = {}
    }

    struct Confirmation: Equatable {
        let title: String
        let message: String
        let confirmTitle: String
    }

    /// The `StatusLine` under the row, by its kind.
    enum Status: Equatable {
        case progress(String), info(String), warning(String)
    }

    static let keyText = "Needs an Anthropic key. Add one in Settings › Keys."

    /// Whether the Keychain holds an Anthropic key, as Settings › Keys last read it.
    var hasKey = false
    private(set) var confirming: Confirmation?
    private(set) var survey = BackfillSurvey(candidates: [], unsummarised: 0, estimateUSD: 0)
    /// The running line's figures; nil when no run is under way.
    private var progress: (done: Int, total: Int)?
    /// The last run's outcome, until the next visit to Settings.
    private var result: BackfillResult?
    @ObservationIgnored private(set) var running: Task<Void, Never>?
    @ObservationIgnored private let deps: Dependencies

    init(deps: Dependencies) {
        self.deps = deps
    }

    var isRunning: Bool { progress != nil }
    private var candidates: Int { survey.candidates.count }

    /// The row and its line: while candidates exist, a run is under way, or this visit's result stands.
    var isVisible: Bool { showsRow || status != nil }
    /// The title, description and pill; gone once no candidate remains.
    var showsRow: Bool { candidates > 0 || isRunning }
    var canStart: Bool { hasKey && !isRunning && candidates > 0 }
    var keyLine: String? { hasKey ? nil : Self.keyText }

    var description: String {
        "\(Self.count(candidates, "summarised meeting has", "summarised meetings have")) no project or tags. Each"
            + " one's summary is read once and the meeting is filed."
    }

    var status: Status? {
        if let progress { return .progress("Tagging older meetings… \(progress.done) of \(progress.total)") }
        guard let result else { return nil }
        let done = result.tagged + result.skipped
        if let reason = result.stopped {
            let reason = reason.hasSuffix(".") ? String(reason.dropLast()) : reason
            return .warning("Stopped after \(done) of \(result.total): \(reason). Run this again to continue.")
        }
        if result.cancelled { return .info("Stopped after \(done) of \(result.total). Run this again to continue.") }
        let tagged = "Tagged \(result.tagged) of \(result.total) meetings."
        guard result.skipped > 0 else { return .info(tagged) }
        return .info("\(tagged) \(result.skipped) could not be tagged; run this again to retry.")
    }

    /// Entering Settings: a new visit drops the last result, unless a run is still under way.
    func refresh() async {
        if !isRunning { result = nil }
        survey = await deps.survey()
    }

    /// The pill: the dialog, with the survey's figures.
    func requestRun() {
        guard canStart else { return }
        let estimate = survey.estimateUSD < 0.01 ? "under $0.01" : "about \(Pricing.dollars(survey.estimateUSD))"
        var message = "Each meeting's title and summary, your project names and hints, and the tags in use are sent"
            + " to Anthropic, one request a meeting. Estimated cost: \(estimate).\n\nMeetings are filed under your"
            + " projects as they are now, so add any missing project first."
        if survey.unsummarised > 0 {
            message += " \(Self.count(survey.unsummarised, "meeting", "meetings")) without a summary"
                + " \(survey.unsummarised == 1 ? "is" : "are") left out."
        }
        confirming = Confirmation(
            title: "Tag \(Self.count(candidates, "older meeting", "older meetings"))?", message: message,
            confirmTitle: "Tag Meetings"
        )
    }

    func cancelConfirmation() {
        confirming = nil
    }

    /// The dialog's Tag Meetings: the only way a run starts.
    func confirm() {
        guard confirming != nil, !isRunning else { return }
        confirming = nil
        result = nil
        progress = (0, candidates)
        let run = deps.run
        let progress: @Sendable (Int, Int) async -> Void = { [weak self] in await self?.advanced($0, $1) }
        running = Task { [weak self] in
            let result = await run(progress)
            await self?.finished(result)
        }
    }

    /// The running line's Cancel, and quitting.
    func cancel() {
        running?.cancel()
    }

    private func advanced(_ done: Int, _ total: Int) {
        guard isRunning else { return }
        progress = (done, total)
    }

    private func finished(_ result: BackfillResult) async {
        progress = nil
        running = nil
        self.result = result
        survey = await deps.survey()
        deps.changed()
    }

    private static func count(_ count: Int, _ one: String, _ many: String) -> String {
        "\(count) \(count == 1 ? one : many)"
    }
}
