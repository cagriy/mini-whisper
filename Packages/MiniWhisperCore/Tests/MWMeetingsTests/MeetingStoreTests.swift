import Foundation
import MWSupport
import MWTestSupport
import Testing

import MWMeetings

@Suite struct MeetingStoreTests {
    private struct Fixture {
        let temp: TempDirectory
        let root: URL
        let store: MeetingStore

        init() throws {
            temp = try TempDirectory()
            root = temp.file("meetings")
            store = MeetingStore(directory: root)
        }

        func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString) }
        var indexURL: URL { root.appendingPathComponent("index.json") }
    }

    private func permissions(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return try #require(attributes[.posixPermissions] as? Int)
    }

    private func contents(_ url: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
    }

    private func segment(_ text: String, at start: Double, speaker: Int = 1) -> Segment {
        Segment(speaker: speaker, start: start, end: start + 1, text: text, session: 1, providerLabel: "S1")
    }

    @Test func createMakesA0700FolderAnd0600Files() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting

        try await fixture.store.create(meeting)

        let folder = fixture.folder(meeting.id)
        #expect(try permissions(fixture.root) == 0o700)
        #expect(try permissions(folder) == 0o700)
        #expect(try contents(folder) == ["meeting.json", "notes.jsonl", "segments.jsonl"])
        for name in try contents(folder) {
            #expect(try permissions(folder.appendingPathComponent(name)) == 0o600)
        }
        #expect(try permissions(fixture.indexURL) == 0o600)
    }

    @Test func appendedSegmentsAndNotesLoadInOrder() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        let segments = [segment("one", at: 1), segment("two", at: 2, speaker: 0), segment("three", at: 3)]
        let notes = [
            Note(time: 1.5, text: "first", createdAt: meeting.startedAt),
            Note(time: 2.5, text: "second\nline", createdAt: meeting.startedAt),
        ]

        try await fixture.store.create(meeting)
        for segment in segments { try await fixture.store.append(segment, to: meeting.id) }
        for note in notes { try await fixture.store.append(note, to: meeting.id) }

        let loaded = try fixture.store.load(meeting.id)
        #expect(loaded == LoadedMeeting(meeting: meeting, segments: segments, notes: notes))
    }

    @Test func updateRewritesMeetingJSONAndItsIndexEntry() async throws {
        let fixture = try Fixture()
        var meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)

        meeting.title = "Renamed"
        meeting.endedAt = meeting.startedAt.addingTimeInterval(600)
        meeting.durationSeconds = 590
        meeting.billing = Billing(engineSeconds: 590, costUSD: 0.07375)
        try await fixture.store.update(meeting)

        #expect(try fixture.store.load(meeting.id).meeting == meeting)
        let entry = try #require(try fixture.store.index().first)
        #expect(entry.id == meeting.id)
        #expect(entry.title == "Renamed")
        #expect(entry.endedAt == meeting.endedAt)
        #expect(entry.duration == 590)
        #expect(entry.costUSD == 0.07375)
        #expect(entry.hasSummary == false)
        #expect(try fixture.store.index().count == 1)
    }

    @Test func retitleStoresTheUsersTitle() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)

        try await fixture.store.retitle(meeting.id, to: "Northwind sync")

        let stored = try fixture.store.load(meeting.id).meeting
        #expect(stored.title == "Northwind sync")
        #expect(stored.titleByUser == true)
        #expect(try fixture.store.index().map(\.title) == ["Northwind sync"])
    }

    @Test func indexExcerptIsTheSummaryOpeningOrTheFirstSegment() async throws {
        let fixture = try Fixture()
        let plain = MeetingFixtures.make().meeting
        try await fixture.store.create(plain)
        try await fixture.store.append(segment("Morning everyone, let's start.", at: 4), to: plain.id)
        try await fixture.store.append(segment("Second thought.", at: 9), to: plain.id)
        try await fixture.store.update(plain)

        let northwind = MeetingFixtures.northwind()
        try await fixture.store.create(northwind.meeting)
        try await fixture.store.update(northwind.meeting)

        let entries = try fixture.store.index()
        let plainEntry = try #require(entries.first { $0.id == plain.id })
        #expect(plainEntry.excerpt == "Morning everyone, let's start.")
        #expect(plainEntry.hasSummary == false)
        let northwindEntry = try #require(entries.first { $0.id == northwind.meeting.id })
        #expect(northwindEntry.excerpt == """
            The Northwind rollout stays on schedule provided the migration script is reviewed by \
            Wednesday, after Priya refreshes staging data tonight.
            """)
        #expect(northwindEntry.hasSummary)
        #expect(northwindEntry.speakerCount == 3)
        #expect(abs(northwindEntry.costUSD - 0.39756) < 1e-9)
        #expect(entries.map(\.id) == [northwind.meeting.id, plain.id])
    }

    @Test func indexExcerptOfATopicSummaryJoinsItsTopics() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make(summary: MeetingFixtures.topicSummary()).meeting
        try await fixture.store.create(meeting)
        try await fixture.store.append(segment("Morning everyone, let's start.", at: 4), to: meeting.id)
        try await fixture.store.update(meeting)

        let entry = try #require(try fixture.store.index().first)
        #expect(entry.excerpt == "Northwind rollout · Enterprise pricing · Demo date")
        #expect(entry.hasSummary)
    }

    @Test func indexCostIncludesReplacedSummaries() async throws {
        let fixture = try Fixture()
        var meeting = MeetingFixtures.northwind().meeting
        meeting.billing.replacedSummaryCostUSD = 0.03106
        meeting.summary = MeetingFixtures.topicSummary()
        try await fixture.store.create(meeting)

        let entry = try #require(try fixture.store.index().first)
        #expect(abs(entry.costUSD - (0.3665 + 0.03106 + 0.03036)) < 1e-9)
        #expect(try fixture.store.load(meeting.id).meeting.billing.replacedSummaryCostUSD == 0.03106)
    }

    @Test func rewriteSegmentsReplacesAtomically() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)
        try await fixture.store.append(segment("one", at: 1), to: meeting.id)
        try await fixture.store.append(segment("two", at: 2), to: meeting.id)

        var edited = segment("one, edited", at: 1)
        edited.edited = true
        try await fixture.store.rewriteSegments([edited], of: meeting.id)
        let later = segment("three", at: 3)
        try await fixture.store.append(later, to: meeting.id)

        #expect(try fixture.store.load(meeting.id).segments == [edited, later])
        #expect(try contents(fixture.folder(meeting.id)) == ["meeting.json", "notes.jsonl", "segments.jsonl"])
        #expect(try contents(fixture.root) == [meeting.id.uuidString, "index.json"].sorted())
        #expect(try permissions(fixture.folder(meeting.id).appendingPathComponent("segments.jsonl")) == 0o600)
    }

    @Test func corruptSegmentLineIsSkippedAndLogged() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)
        let corrupt = try #require(
            Bundle.module.url(forResource: "corrupt-segments", withExtension: "jsonl", subdirectory: "Fixtures")
        )
        let segments = fixture.folder(meeting.id).appendingPathComponent("segments.jsonl")
        try FileManager.default.removeItem(at: segments)
        try FileManager.default.copyItem(at: corrupt, to: segments)

        let sink = CapturingLogSink()
        let loaded = try await Log.withSinks(debug: false, sinks: [sink]) {
            try fixture.store.load(meeting.id)
        }

        #expect(loaded.segments.map(\.text) == ["First line.", "Third line."])
        #expect(sink.lines.contains { $0.contains("skipped 1") })
    }

    @Test func missingIndexIsRebuiltAndPersistedByTheActor() async throws {
        let fixture = try Fixture()
        let first = MeetingFixtures.make().meeting
        let second = MeetingFixtures.northwind().meeting
        try await fixture.store.create(first)
        try await fixture.store.create(second)
        try FileManager.default.removeItem(at: fixture.indexURL)

        let entries = try await fixture.store.refreshIndex()

        #expect(Set(entries.map(\.id)) == [first.id, second.id])
        #expect(try permissions(fixture.indexURL) == 0o600)
        let stored = try MeetingCoding.decoder().decode([IndexEntry].self, from: Data(contentsOf: fixture.indexURL))
        #expect(stored == entries)
    }

    @Test func indexIsMissingOnlyBesideStoredMeetings() async throws {
        let fixture = try Fixture()
        #expect(fixture.store.isIndexMissing == false)

        try await fixture.store.create(MeetingFixtures.make().meeting)
        #expect(fixture.store.isIndexMissing == false)

        try FileManager.default.removeItem(at: fixture.indexURL)
        #expect(fixture.store.isIndexMissing)
        try await fixture.store.refreshIndex()
        #expect(fixture.store.isIndexMissing == false)
    }

    @Test func readerRebuildsInMemoryWithoutWriting() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)
        try FileManager.default.removeItem(at: fixture.indexURL)

        let reader: any MeetingReading = MeetingStore(directory: fixture.root)
        let entries = try reader.index()

        #expect(entries.map(\.id) == [meeting.id])
        #expect(FileManager.default.fileExists(atPath: fixture.indexURL.path) == false)
    }

    @Test func readerReturnsMeetingJSONAlone() async throws {
        let fixture = try Fixture()
        let created = MeetingFixtures.northwind()
        try await fixture.store.create(created.meeting)
        try await fixture.store.rewriteSegments(created.segments, of: created.meeting.id)

        let reader: any MeetingReading = MeetingStore(directory: fixture.root)

        #expect(try reader.meeting(created.meeting.id) == created.meeting)
    }

    @Test func readerSeesCompleteFilesWhileTheActorWrites() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.northwind().meeting
        try await fixture.store.create(meeting)
        let reader: any MeetingReading = MeetingStore(directory: fixture.root)

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for revision in 0..<100 {
                    var renamed = meeting
                    renamed.title = "Revision \(revision)"
                    try await fixture.store.update(renamed)
                }
            }
            group.addTask {
                for _ in 0..<300 {
                    let loaded = try reader.load(meeting.id)
                    let entries = try reader.index()
                    #expect(loaded.meeting.id == meeting.id)
                    #expect(entries.map(\.id) == [meeting.id])
                }
            }
            try await group.waitForAll()
        }
    }

    @Test func deleteRemovesTheFolderAndItsIndexEntry() async throws {
        let fixture = try Fixture()
        let kept = MeetingFixtures.make().meeting
        let deleted = MeetingFixtures.northwind().meeting
        try await fixture.store.create(kept)
        try await fixture.store.create(deleted)
        try await fixture.store.append(segment("gone", at: 1), to: deleted.id)

        try await fixture.store.delete(deleted.id)

        #expect(FileManager.default.fileExists(atPath: fixture.folder(deleted.id).path) == false)
        #expect(try fixture.store.index().map(\.id) == [kept.id])
    }

    @Test func deleteAudioRemovesTheFileAndZeroesAudioBytes() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)
        let audio = fixture.store.audioURL(meeting.id)
        try Data(count: 1000).write(to: audio)
        try await fixture.store.update(meeting)
        #expect(try fixture.store.index().first?.audioBytes == 1000)

        try await fixture.store.deleteAudio(meeting.id)

        #expect(FileManager.default.fileExists(atPath: audio.path) == false)
        #expect(try fixture.store.index().first?.audioBytes == 0)
    }

    private let tag = TestCallTag(scenarioID: "sprint-planning", revision: 1, scenarioTitle: "Sprint planning")

    private func record() -> TestCallRecord {
        TestCallRecord(
            scenario: .init(id: "sprint-planning", revision: 1, title: "Sprint planning"),
            engine: .assemblyaiStreaming,
            overlap: true,
            scoredAt: Date(timeIntervalSince1970: 1_794_395_762),
            voices: [.init(role: .a, character: "Tom", requested: "Daniel", voice: "Daniel")],
            lines: [
                .init(index: 0, role: .a, status: .done, start: 1, end: 3, overlapped: false, reference: "Morning all.",
                      counts: .init(words: 2, substitutions: 0, deletions: 0, insertions: 0),
                      heard: [.init(text: "Morning", op: .match), .init(text: "all", op: .match)],
                      labels: ["1": 2], segmentStart: 1.1, latency: 0.8),
                .init(index: 1, role: .you, status: .notReached, reference: "Thanks."),
            ],
            roles: [.init(role: .a, words: 2, substitutions: 0, deletions: 0, insertions: 0,
                          majorityLabel: 1, majorityLabelName: "Speaker 1", purity: 1)],
            overall: .init(words: 2, substitutions: 0, deletions: 0, insertions: 0),
            crossCredited: .init(voiceWordsAsYou: 0, yourWordsAsVoices: 0),
            latency: .init(median: 0.8, max: 0.8, maxLine: 0)
        )
    }

    @Test func testCallRoundTripsAs0600() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make(test: tag).meeting
        try await fixture.store.create(meeting)

        try await fixture.store.writeTestCall(record(), of: meeting.id)

        #expect(try fixture.store.readTestCall(meeting.id) == record())
        #expect(try permissions(fixture.folder(meeting.id).appendingPathComponent("testcall.json")) == 0o600)
        #expect(try contents(fixture.folder(meeting.id)) == [
            "meeting.json", "notes.jsonl", "segments.jsonl", "testcall.json",
        ])
    }

    @Test func absentTestCallReadsNil() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make(test: tag).meeting
        try await fixture.store.create(meeting)

        #expect(try fixture.store.readTestCall(meeting.id) == nil)
        #expect(try fixture.store.readTestCall(UUID()) == nil)
    }

    @Test func undecodableTestCallThrows() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make(test: tag).meeting
        try await fixture.store.create(meeting)
        try Data("not json".utf8).write(to: fixture.folder(meeting.id).appendingPathComponent("testcall.json"))

        #expect(throws: (any Error).self) { try fixture.store.readTestCall(meeting.id) }
    }

    @Test func indexRowCarriesTheTag() async throws {
        let fixture = try Fixture()
        var meeting = MeetingFixtures.make(test: tag).meeting
        try await fixture.store.create(meeting)
        #expect(try fixture.store.index().first?.test == tag)

        meeting.test?.wer = 0.064
        try await fixture.store.update(meeting)

        let entry = try #require(try fixture.store.index().first)
        #expect(entry.test?.wer == 0.064)
        #expect(entry.test?.scenarioID == "sprint-planning")
    }

    @Test func rescanRebuildsTheTag() async throws {
        let fixture = try Fixture()
        var meeting = MeetingFixtures.make(test: tag).meeting
        meeting.test?.wer = 0.064
        try await fixture.store.create(meeting)
        try await fixture.store.create(MeetingFixtures.northwind().meeting)
        try FileManager.default.removeItem(at: fixture.indexURL)

        let entries = try fixture.store.index()

        #expect(entries.first { $0.id == meeting.id }?.test == meeting.test)
        #expect(entries.first { $0.id == MeetingFixtures.northwindID }?.test == nil)
    }

    // MARK: - Voices

    private func voices() -> MeetingVoices {
        MeetingVoices(route: .local, model: "wespeaker_v2", keys: [
            "1:A": .init(seconds: 21.5, vector: VoiceVector((0..<VoiceVector.dimension).map { Float($0) / 256 })),
        ])
    }

    @Test func voicesRoundTripAt0600() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)

        try await fixture.store.writeVoices(voices(), of: meeting.id)

        #expect(try fixture.store.readVoices(meeting.id) == voices())
        #expect(try permissions(fixture.folder(meeting.id).appendingPathComponent("voices.json")) == 0o600)
        #expect(try contents(fixture.folder(meeting.id)) == [
            "meeting.json", "notes.jsonl", "segments.jsonl", "voices.json",
        ])
    }

    @Test func readVoicesIsNilWithoutTheFile() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)

        #expect(try fixture.store.readVoices(meeting.id) == nil)
        #expect(try fixture.store.readVoices(UUID()) == nil)
    }

    @Test func deleteVoicesRemovesOnlyTheSidecar() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)
        try await fixture.store.writeVoices(voices(), of: meeting.id)

        try await fixture.store.deleteVoices(meeting.id)
        try await fixture.store.deleteVoices(meeting.id)

        #expect(try fixture.store.readVoices(meeting.id) == nil)
        #expect(try contents(fixture.folder(meeting.id)) == ["meeting.json", "notes.jsonl", "segments.jsonl"])
        #expect(try fixture.store.load(meeting.id).meeting == meeting)
    }

    @Test func deletingTheMeetingDeletesItsVoices() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)
        try await fixture.store.writeVoices(voices(), of: meeting.id)

        try await fixture.store.delete(meeting.id)

        #expect(try fixture.store.readVoices(meeting.id) == nil)
        #expect(FileManager.default.fileExists(atPath: fixture.folder(meeting.id).path) == false)
    }

    @Test func aMeetingWithoutVoicesHasNoSidecar() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)
        try await fixture.store.append(segment("one", at: 1), to: meeting.id)
        try await fixture.store.update(meeting)
        try await fixture.store.rewriteSegments([segment("one, edited", at: 1)], of: meeting.id)

        #expect(try contents(fixture.folder(meeting.id)) == ["meeting.json", "notes.jsonl", "segments.jsonl"])
        #expect(try fixture.store.readVoices(meeting.id) == nil)
    }

    // MARK: - Filing

    private func filed(
        _ title: String, project: String?, projectByUser: Bool = false, tags: [String] = [],
        startedAt: Date = Date(timeIntervalSince1970: 1_794_222_000)
    ) -> Meeting {
        var meeting = MeetingFixtures.make(title: title, startedAt: startedAt).meeting
        meeting.updateFiling(MeetingFiling(project: project, projectByUser: projectByUser, tags: tags))
        return meeting
    }

    @Test func indexEntryCarriesTheProjectAndTags() async throws {
        let fixture = try Fixture()
        var meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)

        meeting.updateFiling(MeetingFiling(project: "Northwind", tags: ["budget", "q3 launch"]))
        try await fixture.store.update(meeting)

        let entry = try #require(try fixture.store.index().first)
        #expect(entry.project == "Northwind")
        #expect(entry.tags == ["budget", "q3 launch"])
    }

    @Test func anUnfiledEntryEncodesWithoutProjectOrTags() async throws {
        let fixture = try Fixture()
        var meeting = MeetingFixtures.make().meeting
        meeting.updateFiling(MeetingFiling(projectByUser: true))
        try await fixture.store.create(meeting)

        let entry = try #require(try fixture.store.index().first)
        #expect(entry.project == nil)
        #expect(entry.tags == nil)
        let json = try #require(
            JSONSerialization.jsonObject(with: MeetingCoding.encoder().encode(entry)) as? [String: Any]
        )
        #expect(json["project"] == nil)
        #expect(json["tags"] == nil)
    }

    @Test func anOlderIndexDecodesUnfiled() throws {
        let url = try #require(Bundle.module.url(forResource: "index-v0.5", withExtension: "json", subdirectory: "Fixtures"))

        let index = try MeetingCoding.decoder().decode([IndexEntry].self, from: Data(contentsOf: url))

        let entry = try #require(index.first)
        #expect(entry.project == nil)
        #expect(entry.tags == nil)
    }

    @Test func refileRenamesMatchingMeetingsIgnoringCase() async throws {
        let fixture = try Fixture()
        let alpha = filed("Alpha one", project: "Alpha", projectByUser: true, tags: ["budget"])
        let lower = filed("Alpha two", project: "alpha")
        let beta = filed("Beta", project: "Beta")
        let unfiled = MeetingFixtures.make(title: "Unfiled").meeting
        for meeting in [alpha, lower, beta, unfiled] { try await fixture.store.create(meeting) }

        let count = try await fixture.store.refile(project: "ALPHA", to: "Apex", skipping: [])

        #expect(count == 2)
        let renamed = try fixture.store.meeting(alpha.id).filing
        #expect(renamed?.project == "Apex")
        #expect(renamed?.projectByUser == true)
        #expect(renamed?.tags == ["budget"])
        #expect(try fixture.store.meeting(lower.id).filing?.project == "Apex")
        #expect(try fixture.store.meeting(beta.id).filing?.project == "Beta")
        #expect(try fixture.store.meeting(unfiled.id).filing == nil)
        let projects = Dictionary(uniqueKeysWithValues: try fixture.store.index().map { ($0.id, $0.project) })
        #expect(projects[alpha.id] == "Apex")
        #expect(projects[lower.id] == "Apex")
        #expect(projects[beta.id] == "Beta")
        #expect(projects[unfiled.id] == .some(nil))
    }

    @Test func refileToNilClearsAndHandsTheProjectBack() async throws {
        let fixture = try Fixture()
        let meeting = filed("Alpha", project: "Alpha", projectByUser: true, tags: ["budget"])
        try await fixture.store.create(meeting)

        let count = try await fixture.store.refile(project: "Alpha", to: nil, skipping: [])

        #expect(count == 1)
        let filing = try #require(try fixture.store.meeting(meeting.id).filing)
        #expect(filing.project == nil)
        #expect(filing.projectByUser == false)
        #expect(filing.tags == ["budget"])
        let entry = try #require(try fixture.store.index().first)
        #expect(entry.project == nil)
        #expect(entry.tags == ["budget"])
    }

    @Test func refileSkipsHeldMeetings() async throws {
        let fixture = try Fixture()
        let held = filed("Held", project: "Alpha")
        let stored = filed("Stored", project: "Alpha")
        for meeting in [held, stored] { try await fixture.store.create(meeting) }

        let count = try await fixture.store.refile(project: "Alpha", to: "Apex", skipping: [held.id])

        #expect(count == 1)
        #expect(try fixture.store.meeting(held.id).filing?.project == "Alpha")
        #expect(try fixture.store.meeting(stored.id).filing?.project == "Apex")
        #expect(try fixture.store.index().first { $0.id == held.id }?.project == "Alpha")
    }

    @Test func refileRenamesTheRestWhenOneMeetingFails() async throws {
        let fixture = try Fixture()
        let broken = filed("Broken", project: "Alpha")
        let first = filed("First", project: "Alpha")
        let second = filed("Second", project: "Alpha")
        for meeting in [broken, first, second] { try await fixture.store.create(meeting) }
        try Data("not json".utf8).write(to: fixture.folder(broken.id).appendingPathComponent("meeting.json"))

        await #expect(throws: RefileError(failed: 1)) {
            try await fixture.store.refile(project: "Alpha", to: "Apex", skipping: [])
        }

        #expect(try fixture.store.meeting(first.id).filing?.project == "Apex")
        #expect(try fixture.store.meeting(second.id).filing?.project == "Apex")
        let projects = Dictionary(uniqueKeysWithValues: try fixture.store.index().map { ($0.id, $0.project) })
        #expect(projects[first.id] == "Apex")
        #expect(projects[second.id] == "Apex")
        #expect(projects[broken.id] == "Alpha")
    }

    // MARK: - Amend

    @Test func amendRewritesMeetingJSONAndItsIndexRowInOneCall() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.northwind().meeting
        try await fixture.store.create(meeting)

        try await fixture.store.amend(meeting.id) { meeting in
            var filing = meeting.filing ?? MeetingFiling()
            filing.adopt(project: nil, tags: ["budget"], suggestion: nil)
            meeting.updateFiling(filing)
            meeting.billing.filingCostUSD += 0.0125
        }

        let stored = try fixture.store.meeting(meeting.id)
        #expect(stored.filing?.tags == ["budget"])
        #expect(stored.filing?.asked == true)
        #expect(stored.billing.filingCostUSD == 0.0125)
        #expect(stored.title == meeting.title)
        let entry = try #require(try fixture.store.index().first)
        #expect(entry.tags == ["budget"])
        #expect(abs(entry.costUSD - (meeting.totalCostUSD + 0.0125)) < 1e-9)
    }

    @Test func amendOfAMissingMeetingThrowsAndWritesNothing() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)
        let index = try Data(contentsOf: fixture.indexURL)
        let missing = UUID()

        await #expect(throws: (any Error).self) {
            try await fixture.store.amend(missing) { $0.title = "Amended" }
        }

        #expect(try Data(contentsOf: fixture.indexURL) == index)
        #expect(!FileManager.default.fileExists(atPath: fixture.folder(missing).path))
    }

    // MARK: - Statistics reads

    @Test func meetingReadsOnlyMeetingJSON() async throws {
        let fixture = try Fixture()
        var meeting = MeetingFixtures.make().meeting
        meeting.utcOffsetSeconds = -18000
        meeting.timing = MeetingTiming(transcriptDelay: DelayStats(median: 0.9, p90: 1.6, count: 12))
        try await fixture.store.create(meeting)
        try await fixture.store.append(segment("one", at: 1), to: meeting.id)
        try FileManager.default.removeItem(at: fixture.folder(meeting.id).appendingPathComponent("segments.jsonl"))

        #expect(try fixture.store.meeting(meeting.id) == meeting)
    }

    @Test func meetingOfAMissingFolderThrows() throws {
        let fixture = try Fixture()

        #expect(throws: (any Error).self) { try fixture.store.meeting(UUID()) }
    }

    @Test func modifiedIsTheNewestOfTheThreeFiles() async throws {
        let fixture = try Fixture()
        let meeting = MeetingFixtures.make().meeting
        try await fixture.store.create(meeting)
        try Data(count: 10).write(to: fixture.store.audioURL(meeting.id))
        let base = Date(timeIntervalSince1970: 1_794_222_000)
        func stamp(_ name: String, _ offset: TimeInterval) throws {
            try FileManager.default.setAttributes(
                [.modificationDate: base.addingTimeInterval(offset)],
                ofItemAtPath: fixture.folder(meeting.id).appendingPathComponent(name).path
            )
        }

        try stamp("audio.m4a", 900)
        try stamp("meeting.json", 0)
        try stamp("segments.jsonl", 300)
        try stamp("notes.jsonl", 60)
        #expect(fixture.store.modified(meeting.id) == base.addingTimeInterval(300))

        try stamp("notes.jsonl", 600)
        #expect(fixture.store.modified(meeting.id) == base.addingTimeInterval(600))

        try stamp("meeting.json", 700)
        #expect(fixture.store.modified(meeting.id) == base.addingTimeInterval(700))
    }

    @Test func modifiedIsNilWithoutTheFolder() throws {
        let fixture = try Fixture()

        #expect(fixture.store.modified(UUID()) == nil)
    }

    @Test func audioURLIsInsideTheMeetingFolder() throws {
        let fixture = try Fixture()
        let id = UUID()

        #expect(fixture.store.audioURL(id) == fixture.folder(id).appendingPathComponent("audio.m4a"))
    }
}
