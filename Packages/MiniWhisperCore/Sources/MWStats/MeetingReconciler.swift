import Foundation
import MWMeetings
import MWSupport

/// The stored meetings the reconciler reads. `modified` is the newest modification of a
/// meeting's `meeting.json`, `segments.jsonl` and `notes.jsonl`.
public protocol MeetingSource: MeetingReading {
    func modified(_ id: UUID) -> Date?
}

extension MeetingStore: MeetingSource {}

extension MeetingSource {
    /// The meetings the record holds rows for: ended, and not test calls.
    public func keptMeetings() throws -> [IndexEntry] {
        try index().filter { isKept(test: $0.test, endedAt: $0.endedAt) }
    }
}

private func isKept(test: TestCallTag?, endedAt: Date?) -> Bool {
    test == nil && endedAt != nil
}

/// Meetings read so far in a pass, of those it found out of date.
public struct ReconcileProgress: Sendable, Equatable {
    public var done: Int
    public var total: Int

    public init(done: Int, total: Int) {
        self.done = done
        self.total = total
    }
}

/// Brings `meetings.jsonl`, and `word-counts.json` when given a word cache, up to date with the
/// stored meetings. A meeting is read only when its row is missing, from an earlier figures
/// version, or older than its files, or when it is counted and its word entry is missing or older
/// than its files; an unchanged one costs a stat call. Nothing here throws: a meeting that cannot
/// be read is logged and skipped.
public actor MeetingReconciler: MeetingStatsRecording {
    /// Each meeting read in a pass, then nil once the pass ends.
    public nonisolated let progress: AsyncStream<ReconcileProgress?>
    private let published: AsyncStream<ReconcileProgress?>.Continuation
    private let stats: StatsStore
    private let source: any MeetingSource
    private let words: WordCache?
    /// Stands in for a meeting stored without its UTC offset.
    private let timeZone: @Sendable () -> TimeZone
    private let now: @Sendable () -> Date
    private var pass: Task<Bool, Never>?

    public init(
        stats: StatsStore,
        source: any MeetingSource,
        words: WordCache? = nil,
        timeZone: @escaping @Sendable () -> TimeZone = { .current },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.stats = stats
        self.source = source
        self.words = words
        self.timeZone = timeZone
        self.now = now
        // Unbounded so a reader sees every step in order; a pass yields one value per meeting read.
        (progress, published) = AsyncStream.makeStream()
    }

    /// One pass at a time: a call during a pass waits for that pass and returns its result.
    /// True when a row or a word entry was written or removed.
    @discardableResult
    public func reconcile() async -> Bool {
        if let pass { return await pass.value }
        let pass = Task { await self.run() }
        self.pass = pass
        return await pass.value
    }

    /// After any running pass, the stopped meeting's row and word entry, whether or not they look
    /// out of date.
    public func meetingStopped(_ id: UUID) async {
        if let pass { _ = await pass.value }
        await refresh(id)
    }

    private func run() async -> Bool {
        defer {
            pass = nil
            published.yield(nil)
        }
        let started = ContinuousClock.now
        let kept: [IndexEntry]
        do {
            kept = try source.keptMeetings()
        } catch {
            Log.stats.warning("index.json not read: \(AnyError(error).description)")
            return false
        }
        let rows = await stats.meetingRows()
        let entries = await words?.entries() ?? [:]
        let due = kept.compactMap { meeting -> (id: UUID, row: Bool, words: Bool)? in
            let modified = source.modified(meeting.id)
            let row = isDue(rows[meeting.id], modified: modified)
            let word = words != nil && countsWords(meeting.duration)
                && isStale(entries[meeting.id], modified: modified)
            return row || word ? (meeting.id, row, word) : nil
        }
        var computed = 0
        var tallied = 0
        for (done, meeting) in due.enumerated() {
            let written = await refresh(meeting.id, row: meeting.row, words: meeting.words)
            if written.row { computed += 1 }
            if written.words { tallied += 1 }
            published.yield(ReconcileProgress(done: done + 1, total: due.count))
        }
        let keptIDs = Set(kept.map(\.id))
        let gone = entries.keys.filter { !keptIDs.contains($0) }
        for id in gone { await words?.remove(id) }
        let milliseconds = Int((ContinuousClock.now - started) / .milliseconds(1))
        Log.stats.info(
            "reconcile, \(computed) computed, \(tallied) word entries, \(gone.count) removed, \(milliseconds) ms"
        )
        return computed + tallied + gone.count > 0
    }

    /// As `MeetingRow.isCounted`: a meeting under a minute gets no word entry.
    private func countsWords(_ seconds: Double) -> Bool {
        seconds >= 60
    }

    private func isStale(_ entry: WordEntry?, modified: Date?) -> Bool {
        guard let entry else { return true }
        guard let modified else { return false }
        return modified > entry.computed
    }

    /// `computed` holds whole seconds, so the modification time is cut to whole seconds too:
    /// files written in the second a row was computed do not make it stale.
    private func isDue(_ row: MeetingRow?, modified: Date?) -> Bool {
        guard let row, row.figures >= MeetingFigures.version,
              let computed = StatsTime.parse(row.computed)?.date
        else { return true }
        guard let modified else { return false }
        return modified.timeIntervalSince1970.rounded(.down) > computed.timeIntervalSince1970
    }

    /// One load for whichever of the row and the word entry is asked for. Says which were written:
    /// neither when the meeting cannot be read or is not kept.
    @discardableResult
    private func refresh(_ id: UUID, row: Bool = true, words tally: Bool = true) async -> (row: Bool, words: Bool) {
        let loaded: LoadedMeeting
        do {
            loaded = try source.load(id)
        } catch {
            Log.stats.warning("meeting \(id.uuidString) not reconciled: \(AnyError(error).description)")
            return (false, false)
        }
        guard isKept(test: loaded.meeting.test, endedAt: loaded.meeting.endedAt) else { return (false, false) }
        if row { await stats.upsert(MeetingFigures.compute(loaded, fallback: timeZone(), now: now())) }
        guard tally, let words, countsWords(loaded.meeting.durationSeconds) else { return (row, false) }
        await words.set(WordTally.entry(for: loaded, computed: now()), for: id)
        return (row, true)
    }
}
