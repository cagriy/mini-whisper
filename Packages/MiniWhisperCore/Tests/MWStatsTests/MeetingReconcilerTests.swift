import Foundation
import Testing

import MWMeetings
import MWStats
import MWSupport
import MWTestSupport

@Suite struct MeetingReconcilerTests {
    private static let newYork = TimeZone(identifier: "America/New_York")!
    private static let now = Date(timeIntervalSince1970: 1_795_540_278)  // 2026-11-24T17:11:18Z
    private static let nowText = "2026-11-24T17:11:18+00:00"

    /// Stored meetings in memory. Counts index reads and loads, serves the `modified` dates the
    /// test sets, and while held keeps every load waiting until `release()`.
    private final class SpySource: MeetingSource, @unchecked Sendable {
        private struct Failure: Error {}

        private let condition = NSCondition()
        private let meetings: [LoadedMeeting]
        private let dates: [UUID: Date]
        private let failing: Set<UUID>
        private var held = false
        private var loaded: [UUID] = []
        private var indexed = 0
        private var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

        init(_ meetings: [LoadedMeeting], modified: [UUID: Date] = [:], failing: Set<UUID> = []) {
            self.meetings = meetings
            dates = modified
            self.failing = failing
        }

        var loads: [UUID] { condition.withLock { loaded } }
        var indexReads: Int { condition.withLock { indexed } }

        func hold() {
            condition.withLock { held = true }
        }

        func release() {
            condition.withLock {
                held = false
                condition.broadcast()
            }
        }

        /// Returns once `load` has been entered `count` times.
        func waitUntilLoading(_ count: Int) async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let reached = condition.withLock {
                    if loaded.count < count { waiters.append((count, continuation)) }
                    return loaded.count >= count
                }
                if reached { continuation.resume() }
            }
        }

        func index() throws -> [IndexEntry] {
            condition.withLock { indexed += 1 }
            return meetings.map { loaded in
                let meeting = loaded.meeting
                return IndexEntry(
                    id: meeting.id, title: meeting.title, startedAt: meeting.startedAt, endedAt: meeting.endedAt,
                    duration: meeting.durationSeconds, mode: meeting.mode, app: meeting.app,
                    engine: meeting.engine, speakerCount: meeting.speakers.count, costUSD: meeting.totalCostUSD,
                    hasSummary: meeting.summary != nil, audioBytes: 0, excerpt: "", test: meeting.test
                )
            }
        }

        func load(_ id: UUID) throws -> LoadedMeeting {
            let ready = condition.withLock {
                loaded.append(id)
                let ready = waiters.filter { $0.count <= loaded.count }
                waiters.removeAll { $0.count <= loaded.count }
                return ready
            }
            ready.forEach { $0.continuation.resume() }
            condition.lock()
            while held { condition.wait() }
            condition.unlock()
            guard !failing.contains(id), let meeting = meetings.first(where: { $0.meeting.id == id }) else {
                throw Failure()
            }
            return meeting
        }

        func meeting(_ id: UUID) throws -> Meeting {
            guard let loaded = meetings.first(where: { $0.meeting.id == id }) else { throw Failure() }
            return loaded.meeting
        }

        func modified(_ id: UUID) -> Date? {
            dates[id]
        }
    }

    /// A finished meeting, ten minutes by default, with one segment.
    private func ended(
        id: UUID = UUID(), test: TestCallTag? = nil, finished: Bool = true, seconds: Double = 600,
        text: String = "Hello there."
    ) -> LoadedMeeting {
        var loaded = MeetingFixtures.make(
            id: id,
            segments: [Segment(speaker: 0, start: 1, end: 4, text: text, session: 1)],
            test: test
        )
        if finished {
            loaded.meeting.endedAt = loaded.meeting.startedAt.addingTimeInterval(seconds)
            loaded.meeting.durationSeconds = seconds
        }
        return loaded
    }

    private static let harbour = "The harbour keeper painted the lighthouse and the lighthouse lamp."

    private func figures(_ loaded: LoadedMeeting, at now: Date = MeetingReconcilerTests.now) -> MeetingRow {
        MeetingFigures.compute(loaded, fallback: Self.newYork, now: now)
    }

    private func stats(_ temp: TempDirectory) async -> StatsStore {
        let stats = StatsStore(directory: temp.file("stats"), now: { Self.now })
        await stats.open()
        return stats
    }

    private func reconciler(
        _ stats: StatsStore, _ source: any MeetingSource, now: Date = MeetingReconcilerTests.now,
        words: WordCache? = nil
    ) -> MeetingReconciler {
        MeetingReconciler(stats: stats, source: source, words: words, timeZone: { Self.newYork }, now: { now })
    }

    private func words(_ temp: TempDirectory) -> WordCache {
        WordCache(url: temp.file("word-counts.json"))
    }

    private func tally(_ loaded: LoadedMeeting, at now: Date = MeetingReconcilerTests.now) -> WordEntry {
        WordTally.entry(for: loaded, computed: now)
    }

    /// A row that needs no recomputing, so a test sees the word step alone.
    private func freshRows(_ stats: StatsStore, _ meetings: [LoadedMeeting]) async {
        for meeting in meetings {
            await stats.upsert(MeetingRow(id: meeting.meeting.id, figures: MeetingFigures.version, computed: Self.nowText))
        }
    }

    private static func date(_ text: String) throws -> Date {
        try #require(StatsTime.parse(text)).date
    }

    // MARK: - Which meetings are computed

    @Test func aMissingRowIsComputed() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let meeting = ended()
        let source = SpySource([meeting])

        let changed = await reconciler(stats, source).reconcile()

        #expect(changed)
        #expect(await stats.meetingRows() == [meeting.meeting.id: figures(meeting)])
        #expect(source.loads == [meeting.meeting.id])
    }

    /// A row of an earlier figures version, one computed before its files last changed, and one
    /// whose computed time cannot be read.
    @Test(arguments: [
        (0, "2026-11-24T17:00:00+00:00", "2026-11-24T16:00:00+00:00"),
        (1, "2026-11-24T17:00:00+00:00", "2026-11-24T17:00:01+00:00"),
        (1, "", "2026-11-24T16:00:00+00:00"),
    ])
    func aStaleRowIsComputed(figures version: Int, computed: String, modified: String) async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let meeting = ended()
        await stats.upsert(MeetingRow(id: meeting.meeting.id, words: 999, figures: version, computed: computed))
        let source = SpySource([meeting], modified: [meeting.meeting.id: try Self.date(modified)])

        let changed = await reconciler(stats, source).reconcile()

        #expect(changed)
        #expect(await stats.meetingRows()[meeting.meeting.id] == figures(meeting))
    }

    /// The row's computed time is whole seconds, so files changed within that second are not newer.
    @Test func aFreshRowIsNotLoadedAndNothingChanges() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let earlier = ended(), sameSecond = ended(), noDate = ended()
        for meeting in [earlier, sameSecond, noDate] {
            await stats.upsert(
                MeetingRow(id: meeting.meeting.id, figures: MeetingFigures.version, computed: "2026-11-24T17:00:00+00:00")
            )
        }
        let source = SpySource([earlier, sameSecond, noDate], modified: [
            earlier.meeting.id: try Self.date("2026-11-24T16:59:59+00:00"),
            sameSecond.meeting.id: try Self.date("2026-11-24T17:00:00+00:00").addingTimeInterval(0.75),
        ])

        let changed = await reconciler(stats, source).reconcile()

        #expect(!changed)
        #expect(source.loads.isEmpty)
    }

    @Test func testCallsAndUnfinishedMeetingsAreSkipped() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let tag = TestCallTag(scenarioID: "standup", revision: 1, scenarioTitle: "Stand-up")
        let source = SpySource([ended(test: tag), ended(finished: false)])

        let changed = await reconciler(stats, source).reconcile()

        #expect(!changed)
        #expect(source.loads.isEmpty)
        #expect(await stats.meetingRows().isEmpty)
    }

    @Test func aMeetingThatCannotBeLoadedIsSkippedAndThePassContinues() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let broken = ended(), fine = ended()
        let source = SpySource([broken, fine], failing: [broken.meeting.id])
        let sink = CapturingLogSink()

        let changed = await Log.withSinks(debug: false, sinks: [sink]) {
            await reconciler(stats, source).reconcile()
        }

        #expect(changed)
        #expect(await stats.meetingRows() == [fine.meeting.id: figures(fine)])
        let warning = "WARNING stats meeting \(broken.meeting.id.uuidString) not reconciled: "
        #expect(sink.lines.filter { $0.hasPrefix(warning) }.count == 1)
    }

    // MARK: - One pass at a time

    /// The second call is made while the first pass waits in `load`; the release can only run once
    /// this test's task has left the main actor for the reconciler.
    @MainActor @Test func concurrentCallsShareOnePass() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let first = ended(), second = ended()
        let source = SpySource([first, second])
        let reconciler = reconciler(stats, source)
        source.hold()

        let running = Task { await reconciler.reconcile() }
        await source.waitUntilLoading(1)
        Task { source.release() }
        let joined = await reconciler.reconcile()

        #expect(await running.value)
        #expect(joined)
        #expect(source.indexReads == 1)
        #expect(source.loads.sorted { $0.uuidString < $1.uuidString }
            == [first.meeting.id, second.meeting.id].sorted { $0.uuidString < $1.uuidString })
    }

    @Test func progressCountsEachMeetingThenGoesIdle() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let reconciler = reconciler(stats, SpySource([ended(), ended(), ended()]))

        await reconciler.reconcile()

        var progress = reconciler.progress.makeAsyncIterator()
        var seen: [ReconcileProgress?] = []
        for _ in 0..<4 { seen.append(try #require(await progress.next())) }
        #expect(seen == [
            ReconcileProgress(done: 1, total: 3), ReconcileProgress(done: 2, total: 3),
            ReconcileProgress(done: 3, total: 3), nil,
        ])
    }

    @Test func aPassLogsItsCounts() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let fresh = ended()
        await stats.upsert(MeetingRow(id: fresh.meeting.id, figures: MeetingFigures.version, computed: Self.nowText))
        let source = SpySource([ended(), fresh, ended()])
        let sink = CapturingLogSink()

        _ = await Log.withSinks(debug: false, sinks: [sink]) {
            await reconciler(stats, source).reconcile()
        }

        let pattern = /INFO stats reconcile, 2 computed, 0 word entries, 0 removed, \d+ ms/
        #expect(sink.lines.filter { $0.wholeMatch(of: pattern) != nil }.count == 1)
    }

    // MARK: - A meeting stops

    /// The pass reads `first` and `last`; `stopped` has a fresh row, so only `meetingStopped` reads
    /// it, and only after the pass.
    @MainActor @Test func meetingStoppedWaitsForARunningPassThenUpsertsThatMeetingAlone() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let first = ended(), stopped = ended(), last = ended()
        await stats.upsert(
            MeetingRow(id: stopped.meeting.id, words: 999, figures: MeetingFigures.version, computed: Self.nowText)
        )
        let source = SpySource([first, stopped, last])
        let reconciler = reconciler(stats, source)
        source.hold()

        let pass = Task { await reconciler.reconcile() }
        await source.waitUntilLoading(1)
        Task { source.release() }
        await reconciler.meetingStopped(stopped.meeting.id)

        #expect(await pass.value)
        #expect(source.loads == [first.meeting.id, last.meeting.id, stopped.meeting.id])
        #expect(await stats.meetingRows()[stopped.meeting.id] == figures(stopped))
    }

    @Test func meetingStoppedSkipsATestCallAndAnUnfinishedMeeting() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let tag = TestCallTag(scenarioID: "standup", revision: 1, scenarioTitle: "Stand-up")
        let testCall = ended(test: tag), unfinished = ended(finished: false), kept = ended()
        let reconciler = reconciler(stats, SpySource([testCall, unfinished, kept]))

        for meeting in [testCall, unfinished, kept] { await reconciler.meetingStopped(meeting.meeting.id) }

        #expect(await stats.meetingRows() == [kept.meeting.id: figures(kept)])
    }

    // MARK: - Word counts

    @Test func aKeptMeetingOfAMinuteOrMoreGetsAWordEntryAndShorterOnesAndTestCallsNone() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let words = words(temp)
        let tag = TestCallTag(scenarioID: "standup", revision: 1, scenarioTitle: "Stand-up")
        let minute = ended(seconds: 60, text: Self.harbour), long = ended(text: Self.harbour)
        let short = ended(seconds: 59, text: Self.harbour), testCall = ended(test: tag, text: Self.harbour)
        let source = SpySource([minute, long, short, testCall])

        await reconciler(stats, source, words: words).reconcile()

        #expect(await words.entries() == [minute.meeting.id: tally(minute), long.meeting.id: tally(long)])
        #expect(try #require(await words.entries()[long.meeting.id]).words["lighthouse"] == 2)
        #expect(source.loads.count == 3)
    }

    /// One load serves both the row and the entry.
    @Test func aMeetingNeedingItsRowAndItsEntryIsLoadedOnce() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let words = words(temp)
        let meeting = ended(text: Self.harbour)
        let source = SpySource([meeting])

        await reconciler(stats, source, words: words).reconcile()

        #expect(source.loads == [meeting.meeting.id])
        #expect(await stats.meetingRows() == [meeting.meeting.id: figures(meeting)])
        #expect(await words.entries() == [meeting.meeting.id: tally(meeting)])
    }

    /// The rows are fresh, so only the entries decide what is read: one older than its files, one
    /// missing, one newer, one whose files have no date.
    @Test func aStaleOrMissingEntryIsComputedAndAFreshOneIsNotRead() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let words = words(temp)
        let stale = ended(text: Self.harbour), missing = ended(text: Self.harbour)
        let fresh = ended(text: Self.harbour), noDate = ended(text: Self.harbour)
        await freshRows(stats, [stale, missing, fresh, noDate])
        let old = WordEntry(
            computed: try Self.date("2026-11-24T16:00:00+00:00"), language: "en", nouns: true,
            words: ["anchor": 1], topics: []
        )
        let current = WordEntry(
            computed: try Self.date("2026-11-24T17:00:00+00:00"), language: "en", nouns: true,
            words: ["anchor": 1], topics: []
        )
        await words.set(old, for: stale.meeting.id)
        await words.set(current, for: fresh.meeting.id)
        await words.set(old, for: noDate.meeting.id)
        let source = SpySource([stale, missing, fresh, noDate], modified: [
            stale.meeting.id: try Self.date("2026-11-24T16:00:01+00:00"),
            missing.meeting.id: try Self.date("2026-11-24T16:00:00+00:00"),
            fresh.meeting.id: try Self.date("2026-11-24T16:59:59+00:00"),
        ])

        let changed = await reconciler(stats, source, words: words).reconcile()

        #expect(changed)
        #expect(Set(source.loads) == [stale.meeting.id, missing.meeting.id])
        #expect(await words.entries() == [
            stale.meeting.id: tally(stale), missing.meeting.id: tally(missing),
            fresh.meeting.id: current, noDate.meeting.id: old,
        ])
    }

    @Test func anEntryWhoseMeetingIsNoLongerKeptIsRemoved() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let words = words(temp)
        let kept = ended(text: Self.harbour)
        let tag = TestCallTag(scenarioID: "standup", revision: 1, scenarioTitle: "Stand-up")
        let testCall = ended(test: tag), unfinished = ended(finished: false)
        await freshRows(stats, [kept])
        let entry = tally(kept)
        let deleted = UUID()
        for id in [kept.meeting.id, testCall.meeting.id, unfinished.meeting.id, deleted] {
            await words.set(entry, for: id)
        }
        let source = SpySource([kept, testCall, unfinished])

        let changed = await reconciler(stats, source, words: words).reconcile()

        #expect(changed)
        #expect(source.loads.isEmpty)
        #expect(await words.entries() == [kept.meeting.id: entry])
    }

    @Test func nothingChangesWhenEveryRowAndEntryIsFresh() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let words = words(temp)
        let meeting = ended(text: Self.harbour)
        let reconciler = reconciler(stats, SpySource([meeting]), words: words)

        #expect(await reconciler.reconcile())
        #expect(!(await reconciler.reconcile()))
    }

    @Test func aPassLogsItsWordEntriesAndRemovalsAndNoWord() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let words = words(temp)
        let first = ended(text: Self.harbour), second = ended(text: Self.harbour)
        await freshRows(stats, [first, second])
        await words.set(tally(first), for: UUID())
        let source = SpySource([first, second])
        let sink = CapturingLogSink()

        _ = await Log.withSinks(debug: true, sinks: [sink]) {
            await reconciler(stats, source, words: words).reconcile()
        }

        let pattern = /INFO stats reconcile, 0 computed, 2 word entries, 1 removed, \d+ ms/
        #expect(sink.lines.filter { $0.wholeMatch(of: pattern) != nil }.count == 1)
        for word in ["harbour", "keeper", "lighthouse", "lamp"] {
            #expect(sink.lines.allSatisfy { !$0.localizedCaseInsensitiveContains(word) }, "\(word)")
        }
    }

    @Test func meetingStoppedAddsTheStoppedMeetingsEntry() async throws {
        let temp = try TempDirectory()
        let stats = await stats(temp)
        let words = words(temp)
        let tag = TestCallTag(scenarioID: "standup", revision: 1, scenarioTitle: "Stand-up")
        let kept = ended(text: Self.harbour), short = ended(seconds: 59, text: Self.harbour)
        let testCall = ended(test: tag, text: Self.harbour)
        let reconciler = reconciler(stats, SpySource([kept, short, testCall]), words: words)

        for meeting in [kept, short, testCall] { await reconciler.meetingStopped(meeting.meeting.id) }

        #expect(await words.entries() == [kept.meeting.id: tally(kept)])
    }

    // MARK: - Through a real store

    @Test func keptMeetingsAreEndedAndNotTests() async throws {
        let temp = try TempDirectory()
        let store = MeetingStore(directory: temp.file("meetings"))
        let tag = TestCallTag(scenarioID: "standup", revision: 1, scenarioTitle: "Stand-up")
        let kept = ended()
        for loaded in [kept, ended(test: tag), ended(finished: false)] {
            try await store.create(loaded.meeting)
        }

        #expect(try store.keptMeetings().map(\.id) == [kept.meeting.id])
    }

    /// No transcript, note, title or name reaches `stats/`, and a second pass over unchanged
    /// files reads nothing.
    @Test func northwindThroughARealStoreLeavesNoTextInStats() async throws {
        let temp = try TempDirectory()
        let store = MeetingStore(directory: temp.file("meetings"))
        let northwind = MeetingFixtures.northwind()
        try await store.create(northwind.meeting)
        for segment in northwind.segments { try await store.append(segment, to: northwind.meeting.id) }
        for note in northwind.notes { try await store.append(note, to: northwind.meeting.id) }
        let stats = await stats(temp)
        let words = words(temp)
        // Later than the files' real modification times.
        let reconciler = reconciler(stats, store, now: Date(timeIntervalSince1970: 1_900_000_000), words: words)

        #expect(await reconciler.reconcile())
        #expect(!(await reconciler.reconcile()))
        #expect(Array(await words.entries().keys) == [northwind.meeting.id])

        let folder = temp.file("stats")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names == ["meetings.jsonl"])
        let bytes = try names.map { try String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) }
            .joined()
        #expect(bytes.contains(northwind.meeting.id.uuidString))
        let meeting = northwind.meeting
        let texts = northwind.segments.map(\.text) + northwind.notes.map(\.text)
            + [meeting.title, meeting.userName] + meeting.speakers.map(\.name)
            + ["Northwind", "Marta", "Priya", "Alex"]
        for text in texts {
            #expect(!bytes.contains(text), "\(text)")
        }
    }
}
