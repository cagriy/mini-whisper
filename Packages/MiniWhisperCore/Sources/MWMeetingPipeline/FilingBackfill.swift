import Foundation
import MWConfig
import MWMeetings
import MWSupport
import MWTranscription
import MWUsage

/// How a Tag older meetings run ended. `tagged` meetings gained a project or tags; `skipped`
/// ones did not and, unless a block was answered, stay candidates.
public struct BackfillResult: Sendable, Equatable {
    public let total: Int, tagged: Int, skipped: Int
    /// The error that ended the run, when one did.
    public let stopped: String?
    public let cancelled: Bool

    public init(total: Int, tagged: Int, skipped: Int, stopped: String?, cancelled: Bool) {
        self.total = total
        self.tagged = tagged
        self.skipped = skipped
        self.stopped = stopped
        self.cancelled = cancelled
    }
}

/// Tag older meetings: files the meetings summarised before filing existed, one request at a
/// time, through the summary's filing rules (design §5 Control flow, Tag older meetings; R22–R29).
public actor FilingBackfill {
    private let store: MeetingStore
    private let config: ConfigStore
    private let client: any Summarizing
    private let usage: any UsageRecording
    /// Meetings a meeting page holds, which the run must not write.
    private let held: @Sendable () async -> Set<UUID>
    private let log = Log.meeting

    public init(
        store: MeetingStore, config: ConfigStore, client: any Summarizing, usage: any UsageRecording,
        held: @escaping @Sendable () async -> Set<UUID>
    ) {
        self.store = store
        self.config = config
        self.client = client
        self.usage = usage
        self.held = held
    }

    public func survey() async -> BackfillSurvey {
        let settings = await config.load()
        let projects = settings.meetingProjects
        let entries = index()
        let vocabulary = FilingVocabulary.tags(in: entries, limit: FilingRequest.vocabularyLimit).map(\.tag)
        return BackfillSurvey(
            meetings: kept(entries),
            request: { BackfillPrompt.request(for: $0, projects: projects, vocabulary: vocabulary) },
            overrides: settings.pricingOverrides
        )
    }

    /// One pass over the candidates, in index order. Cancelling stops before the next request
    /// and abandons the one in flight unbilled; a later run continues with what remains.
    public func run(progress: @escaping @Sendable (_ done: Int, _ total: Int) async -> Void) async -> BackfillResult {
        let started = ContinuousClock.now
        let candidates = kept(index()).filter(\.awaitsFiling).map(\.id)
        log.info("filing backfill: started, \(candidates.count) candidates")
        var tagged = 0, skipped = 0
        var stopped: String?
        var cancelled = false
        for id in candidates {
            if Task.isCancelled {
                cancelled = true
                break
            }
            switch await file(id) {
            case .tagged: tagged += 1
            case .skipped: skipped += 1
            case .cancelled: cancelled = true
            case .stopped(let reason): stopped = reason
            }
            if cancelled || stopped != nil { break }
            await progress(tagged + skipped, candidates.count)
        }
        if let stopped { log.warning("filing backfill: stopped: \(stopped)") }
        let milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
        let ending = stopped != nil ? ", stopped" : cancelled ? ", cancelled" : ""
        log.info(
            "filing backfill: \(candidates.count) total, \(tagged) tagged, \(skipped) skipped, \(milliseconds) ms"
                + ending
        )
        return BackfillResult(
            total: candidates.count, tagged: tagged, skipped: skipped, stopped: stopped, cancelled: cancelled
        )
    }

    private enum Outcome {
        case tagged, skipped, cancelled
        case stopped(String)
    }

    /// Design §5 Control flow, Tag older meetings 3.2–3.7.
    private func file(_ id: UUID) async -> Outcome {
        guard !(await held().contains(id)),
              let meeting = try? store.meeting(id), meeting.awaitsFiling
        else { return .skipped }
        let settings = await config.load()
        let request = FilingRequest.current(for: meeting, projects: settings.meetingProjects, index: store)
        let result: SummaryResult
        do {
            result = try await client.summarise(
                system: BackfillPrompt.system(request), user: BackfillPrompt.user(meeting, request)
            )
        } catch {
            return Task.isCancelled ? .cancelled : .stopped(AnyError(error).description)
        }
        if Task.isCancelled { return .cancelled }
        if result.refusalCategory != nil { return .skipped }

        let bill = MeetingBilling(engine: meeting.engine, overrides: settings.pricingOverrides)
            .summaryUsage(result.usage)
        do {
            try await usage.add(bill)
        } catch {
            log.warning("usage not recorded: \(AnyError(error).description)")
        }
        if await held().contains(id) { return .skipped }

        let cost = bill.costUSD
        guard let reply = FilingReply.peel(result.text).filing else {
            try? await store.amend(id) { $0.billing.filingCostUSD += cost }
            return .skipped
        }
        // The config as it is at the reply: a project renamed or deleted meanwhile is not stored.
        let current = await config.load().meetingProjects
        var filed = false
        do {
            try await store.amend(id) { meeting in
                var filing = meeting.filing ?? MeetingFiling()
                let resolved = reply.resolved(for: request, current: current, declined: filing.declinedProjects)
                filing.adopt(project: resolved.project, tags: resolved.tags, suggestion: resolved.suggestion)
                meeting.updateFiling(filing)
                meeting.billing.filingCostUSD += cost
            }
            let filing = try store.meeting(id).filing
            filed = filing?.project != nil || !(filing?.tags ?? []).isEmpty
        } catch {
            log.warning("filing backfill: a meeting could not be written: \(AnyError(error).description)")
        }
        return filed ? .tagged : .skipped
    }

    /// The index; empty, with a warning, when it cannot be read.
    private func index() -> [IndexEntry] {
        do {
            return try store.index()
        } catch {
            // No error text: a decoding error can quote the index, and the index holds tags.
            log.warning("filing backfill: the index is unreadable")
            return []
        }
    }

    /// Every kept meeting's `meeting.json`, in index order; an unreadable one is left out.
    private func kept(_ entries: [IndexEntry]) -> [Meeting] {
        entries.compactMap { try? store.meeting($0.id) }
    }
}

extension FilingRequest {
    /// The tags in use a request carries, most used first (R3).
    static let vocabularyLimit = 150

    /// A meeting's request from `projects` and the index as they are now: no project list for a
    /// project fixed or cleared by hand (R6), and the 150 tags used most.
    static func current(for meeting: Meeting, projects: [MeetingProject], index: any MeetingReading) -> FilingRequest {
        var vocabulary: [String] = []
        do {
            vocabulary = FilingVocabulary.tags(in: try index.index(), limit: vocabularyLimit).map(\.tag)
        } catch {
            // No error text: a decoding error can quote the index, and the index holds tags.
            Log.meeting.warning("filing: the index is unreadable; no tags in use are sent")
        }
        return BackfillPrompt.request(for: meeting, projects: projects, vocabulary: vocabulary)
    }
}
