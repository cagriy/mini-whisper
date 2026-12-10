import Foundation
import MWSupport
import MWTestSupport
import Testing

import MWStats

@Suite struct WordCacheTests {
    private static let computed = Date(timeIntervalSince1970: 1_795_540_278.25)

    private func entry(_ words: [String: Int], topics: [String] = []) -> WordEntry {
        WordEntry(computed: Self.computed, language: "en", nouns: true, words: words, topics: topics)
    }

    private func mode(of url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    private func setMode(_ mode: Int, of url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }

    private func document(_ url: URL) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    @Test func anAbsentFileHoldsNoEntriesAndIsNotCreatedByReading() async throws {
        let temp = try TempDirectory()
        let url = temp.file("word-counts.json")

        #expect(await WordCache(url: url).entries().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func setRemoveAndClearReachTheFileAndANewCacheReadsThem() async throws {
        let temp = try TempDirectory()
        let url = temp.file("word-counts.json")
        let cache = WordCache(url: url)
        let first = UUID(), second = UUID()

        await cache.set(entry(["lighthouse": 3], topics: ["lighthouse"]), for: first)
        await cache.set(entry(["harbour": 2]), for: second)
        #expect(await cache.entries() == [first: entry(["lighthouse": 3], topics: ["lighthouse"]), second: entry(["harbour": 2])])
        #expect(await WordCache(url: url).entries() == cache.entries())

        await cache.set(entry(["harbour": 5]), for: second)
        await cache.remove(first)
        #expect(await cache.entries() == [second: entry(["harbour": 5])])
        #expect(await WordCache(url: url).entries() == [second: entry(["harbour": 5])])

        await cache.clear()
        #expect(await cache.entries().isEmpty)
        #expect(await WordCache(url: url).entries().isEmpty)
    }

    @Test func theFileIsSchemaOneKeyedByMeetingAndOwnerOnlyAfterEveryRewrite() async throws {
        let temp = try TempDirectory()
        let url = temp.file("word-counts.json")
        let cache = WordCache(url: url)
        let id = UUID()

        await cache.set(entry(["lighthouse": 3], topics: ["lighthouse"]), for: id)
        let written = try document(url)
        #expect(written["schema"] as? Int == 1)
        let meetings = try #require(written["meetings"] as? [String: Any])
        #expect(Array(meetings.keys) == [id.uuidString])
        let stored = try #require(meetings[id.uuidString] as? [String: Any])
        #expect(stored["words"] as? [String: Int] == ["lighthouse": 3])
        #expect(stored["topics"] as? [String] == ["lighthouse"])
        #expect(try mode(of: url) == 0o600)

        try setMode(0o644, of: url)
        await cache.remove(id)
        #expect(try document(url)["meetings"] as? [String: Any] != nil)
        #expect((try document(url)["meetings"] as? [String: Any])?.isEmpty == true)
        #expect(try mode(of: url) == 0o600)

        try setMode(0o644, of: url)
        await cache.clear()
        #expect(try document(url)["schema"] as? Int == 1)
        #expect(try mode(of: url) == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: temp.url.path) == ["word-counts.json"])
    }

    @Test func removingAnAbsentEntryLeavesTheFileAlone() async throws {
        let temp = try TempDirectory()
        let url = temp.file("word-counts.json")

        await WordCache(url: url).remove(UUID())

        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test(arguments: [#"{"schema":1,"meetings":"#, #"{"schema":2,"meetings":{}}"#, "not json"])
    func anUnreadableFileReadsAsEmptyWithAWarning(contents: String) async throws {
        let temp = try TempDirectory()
        let url = temp.file("word-counts.json")
        try Data(contents.utf8).write(to: url)
        let sink = CapturingLogSink()

        let entries = await Log.withSinks(debug: false, sinks: [sink]) { await WordCache(url: url).entries() }

        #expect(entries.isEmpty)
        #expect(sink.lines.filter { $0.hasPrefix("WARNING stats word-counts.json not read: ") }.count == 1)
    }

    @Test func aFileWithoutReadPermissionReadsAsEmptyWithAWarningAndIsRebuiltOnTheNextSet() async throws {
        let temp = try TempDirectory()
        let url = temp.file("word-counts.json")
        await WordCache(url: url).set(entry(["lighthouse": 3]), for: UUID())
        try setMode(0o200, of: url)
        defer { try? setMode(0o600, of: url) }
        let cache = WordCache(url: url)
        let sink = CapturingLogSink()
        let id = UUID()

        let entries = await Log.withSinks(debug: false, sinks: [sink]) { await cache.entries() }
        await cache.set(entry(["harbour": 1]), for: id)

        #expect(entries.isEmpty)
        #expect(sink.lines.filter { $0.hasPrefix("WARNING stats word-counts.json not read: ") }.count == 1)
        #expect(try mode(of: url) == 0o600)
        #expect(await WordCache(url: url).entries() == [id: entry(["harbour": 1])])
    }

    @Test func aFileThatCannotBeWrittenIsLoggedAndMemoryMovesOn() async throws {
        let temp = try TempDirectory()
        let url = temp.file("blocked").appendingPathComponent("word-counts.json")
        try Data().write(to: temp.file("blocked"))
        let cache = WordCache(url: url)
        let sink = CapturingLogSink()
        let id = UUID()

        await Log.withSinks(debug: false, sinks: [sink]) { await cache.set(entry(["harbour": 1]), for: id) }

        #expect(await cache.entries() == [id: entry(["harbour": 1])])
        #expect(sink.lines.filter { $0.hasPrefix("WARNING stats word-counts.json not written: ") }.count == 1)
        #expect(sink.lines.allSatisfy { !$0.contains("harbour") })
    }
}
