import Foundation
import MWTestSupport
import Testing

import MWMeetings

@Suite struct FilingVocabularyTests {
    private static let base = Date(timeIntervalSince1970: 1_794_222_000)

    private func entry(
        _ tags: [String]?, at offset: TimeInterval = 0, test: TestCallTag? = nil
    ) -> IndexEntry {
        IndexEntry(
            id: UUID(), title: "Meeting", startedAt: Self.base.addingTimeInterval(offset), endedAt: nil,
            duration: 0, mode: .remote, app: nil, engine: .speechmaticsStandard, speakerCount: 1,
            costUSD: 0, hasSummary: false, audioBytes: 0, excerpt: "", test: test, tags: tags
        )
    }

    @Test func ordersByCountThenLatestUseThenName() {
        let entries = [
            entry(["budget", "hiring"], at: 0),
            entry(["budget", "roadmap"], at: 100),
            entry(["alpha", "zeta"], at: 50),
            entry(["hiring"], at: 10),
            entry(nil, at: 200),
        ]

        let uses = FilingVocabulary.tags(in: entries, limit: 150)

        #expect(uses == [
            TagUse(tag: "budget", count: 2),
            TagUse(tag: "hiring", count: 2),
            TagUse(tag: "roadmap", count: 1),
            TagUse(tag: "alpha", count: 1),
            TagUse(tag: "zeta", count: 1),
        ])
    }

    @Test func honoursTheLimit() {
        let entries = [entry(["a", "b", "c"]), entry(["a", "b"]), entry(["a"])]

        #expect(FilingVocabulary.tags(in: entries, limit: 2).map(\.tag) == ["a", "b"])
        #expect(FilingVocabulary.tags(in: entries, limit: 0).isEmpty)
        #expect(FilingVocabulary.tags(in: entries, limit: .max).count == 3)
    }

    @Test func excludesTestCalls() {
        let tag = TestCallTag(scenarioID: "sprint-planning", revision: 1, scenarioTitle: "Sprint planning")
        let entries = [entry(["budget"]), entry(["budget", "sprint"], test: tag)]

        #expect(FilingVocabulary.tags(in: entries, limit: 150) == [TagUse(tag: "budget", count: 1)])
    }

    @Test func noEntriesNoTags() {
        #expect(FilingVocabulary.tags(in: [], limit: 150).isEmpty)
    }
}
