import Foundation
import MWSupport
import MWTestSupport
import Testing

import MWAgentAccess
import MWGraph
import MWMeetings
import MWVoices

@Suite struct MeetingsCLITests {
    private let generator = "Mini Whisper 0.6.0"
    private let utc = TimeZone(identifier: "UTC")!
    private let northwind = MeetingFixtures.northwindID.uuidString.lowercased()

    private struct Output {
        var status: Int32
        var out: String
        var err: String
    }

    private func run(_ arguments: [String], on seeded: SeededMeetings) -> Output {
        run(arguments, reader: seeded.store)
    }

    private func run(_ arguments: [String], reader: any MeetingReading) -> Output {
        let cli = MeetingsCLI(reader: reader, generator: generator, timeZone: utc)
        var out = ""
        var err = ""
        let status = cli.run(arguments, out: { out += $0 }, err: { err += $0 })
        return Output(status: status, out: out, err: err)
    }

    private func expectOneErrorLine(
        _ output: Output, _ line: String, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(output.status == 2, sourceLocation: sourceLocation)
        #expect(output.out.isEmpty, sourceLocation: sourceLocation)
        #expect(output.err == line + "\n", sourceLocation: sourceLocation)
    }

    @Test func listPrintsOneLinePerMeeting() async throws {
        let seeded = try await SeededMeetings()

        let output = run(["list"], on: seeded)

        #expect(output.status == 0)
        #expect(output.out == """
            7f3a9c2e-5b1d-4e0a-9c77-2d8f1a6b3c40  2026-11-09  14:30  00:48:52  Northwind rollout sync
            b52e04a1-3c7d-4f21-a8e9-5d0c6b7a1f22  2026-11-09  11:00  00:00:00  Zoom · 9 Nov 2026 11:00
            7f3a9c2e-9999-4999-8999-999999999999  2026-11-08  09:00  00:00:00  Planning

            """)
    }

    @Test func listJSONIsTheIndex() async throws {
        let seeded = try await SeededMeetings()

        let output = run(["list", "--json"], on: seeded)

        #expect(output.out.hasSuffix("]\n"))
        let decoded = try MeetingCoding.decoder().decode([IndexEntry].self, from: Data(output.out.utf8))
        #expect(decoded == (try seeded.store.index()))
        #expect(decoded.count == 3)
    }

    @Test func transcriptPrintsExactlyMeetingMarkdown() async throws {
        let seeded = try await SeededMeetings()

        let byID = run(["transcript", northwind], on: seeded)
        let byPrefix = run(["transcript", "b52e04a1"], on: seeded)

        let expected = MeetingMarkdown.transcript(
            try seeded.store.load(MeetingFixtures.northwindID), generator: generator, timeZone: utc
        )
        #expect(byID.out == expected)
        #expect(byPrefix.out == MeetingMarkdown.transcript(
            try seeded.store.load(SeededMeetings.standupID), generator: generator, timeZone: utc
        ))
    }

    @Test func summaryPrintsExactlyMeetingMarkdown() async throws {
        let seeded = try await SeededMeetings()

        let output = run(["summary", "7f3a9c2e-5b1d"], on: seeded)

        let expected = try MeetingMarkdown.summary(
            try seeded.store.load(MeetingFixtures.northwindID), generator: generator, timeZone: utc
        )
        #expect(output.out == expected)
    }

    @Test func summaryOfAMeetingWithoutOneExits2() async throws {
        let seeded = try await SeededMeetings()

        expectOneErrorLine(run(["summary", "b52e04a1"], on: seeded), "no summary for meeting b52e04a1")
    }

    @Test func searchPrintsIdTimeSourceSnippet() async throws {
        let seeded = try await SeededMeetings()

        let maintenance = run(["search", "maintenance"], on: seeded)
        #expect(maintenance.out == """
            \(northwind)  00:40:05  note  Ask ops for a Wednesday maintenance window
            \(northwind)  -  summary  Alex: ask ops for a Wednesday maintenance window.

            """)

        // Words are joined into one query; a title-only match prints the title.
        let lines = run(["search", "migration", "script"], on: seeded).out.split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines.first?.hasPrefix("\(northwind)  00:39:02  transcript  ") == true)
        #expect(lines.first?.contains("migration script") == true)
        #expect(lines.last == "\(northwind)  00:12:40  note  Marta owns the migration script; review by Thu")

        #expect(run(["search", "planning"], on: seeded).out == """
            7f3a9c2e-9999-4999-8999-999999999999  -  title  Planning

            """)
    }

    @Test func searchJSON() async throws {
        let seeded = try await SeededMeetings()

        let output = run(["search", "migration", "--json"], on: seeded)

        let decoded = try JSONDecoder().decode([SearchHit].self, from: Data(output.out.utf8))
        let loaded = try seeded.store.index().map { try seeded.store.load($0.id) }
        #expect(decoded == MeetingSearch().search("migration", in: loaded))
        #expect(decoded.map(\.meetingID) == [MeetingFixtures.northwindID, SeededMeetings.standupID])
    }

    @Test func unknownIdExits2WithOneStderrLine() async throws {
        let seeded = try await SeededMeetings()

        expectOneErrorLine(run(["transcript", "0123abcd"], on: seeded), "no meeting 0123abcd")
        let unknown = "00000000-0000-4000-8000-000000000000"
        expectOneErrorLine(run(["summary", unknown], on: seeded), "no meeting \(unknown)")
        expectOneErrorLine(
            run(["transcript", "../etc"], on: seeded),
            "invalid meeting id ../etc: use a UUID or at least its first 8 hex characters"
        )
        expectOneErrorLine(run(["transcript", "7f3a9c2e"], on: seeded), "ambiguous meeting id 7f3a9c2e")
    }

    @Test(arguments: [
        ["frobnicate"], [], ["list", "extra"], ["transcript"], ["transcript", "b52e04a1", "x"],
        ["summary"], ["search"], ["search", "--json"], ["search", " "],
        ["list", "--project"], ["list", "--tag"], ["list", "--project", "--json"], ["list", "--tag", "--project", "A"],
        ["list", "--project", "A", "--project", "B"], ["list", "--tag", "a", "--tag", "b"],
        ["list", "--colour", "red"], ["list", "--json", "--project", "A"], ["list", "Alpha"],
        ["graph", "--range"], ["graph", "--focus"], ["graph", "--range", "7d"], ["graph", "--bogus"],
        ["graph", "--bogus", "x"], ["graph", "Orla"], ["graph", "--range", "all", "--range", "90d"],
        ["graph", "--focus", "a", "--focus", "b"], ["graph", "--range", "--focus", "Orla"],
        ["graph", "--json", "--range", "all"], ["graph", "--focus", "--json"],
    ])
    func unknownSubcommandExits2WithUsage(_ arguments: [String]) async throws {
        let seeded = try await SeededMeetings()

        let output = run(arguments, on: seeded)

        #expect(output.status == 2)
        #expect(output.out.isEmpty)
        #expect(output.err.hasPrefix("usage: mini-whisper meetings list [--project <name>] [--tag <tag>] [--json]\n"))
    }

    // MARK: Projects and tags

    private func id(_ uuid: UUID) -> String { uuid.uuidString.lowercased() }

    private func listedIDs(_ output: Output) -> [String] {
        output.out.split(separator: "\n").map { String($0.prefix(36)) }
    }

    @Test func listFiltersByProjectIgnoringCase() {
        let output = run(["list", "--project", "ALPHA"], reader: FiledMeetings.reader())

        #expect(output.status == 0)
        #expect(output.err.isEmpty)
        #expect(output.out == """
            \(id(FiledMeetings.kickoffID))  2026-11-09  11:30  00:00:00  Alpha kickoff
            \(id(FiledMeetings.reviewID))  2026-11-09  11:20  00:00:00  Alpha review

            """)
    }

    @Test func listFiltersByTagAfterLowercasing() {
        let output = run(["list", "--tag", "Budget"], reader: FiledMeetings.reader())

        #expect(listedIDs(output) == [id(FiledMeetings.kickoffID), id(FiledMeetings.betaID)])
    }

    @Test func projectAndTagCombineInEitherOrder() throws {
        let reader = FiledMeetings.reader()

        for arguments in [["--project", "alpha", "--tag", "budget"], ["--tag", "budget", "--project", "alpha"]] {
            #expect(listedIDs(run(["list"] + arguments, reader: reader)) == [id(FiledMeetings.kickoffID)])
            let json = run(["list"] + arguments + ["--json"], reader: reader)
            let entries = try MeetingCoding.decoder().decode([IndexEntry].self, from: Data(json.out.utf8))
            #expect(entries.map(\.id) == [FiledMeetings.kickoffID])
        }
    }

    @Test func noMatchPrintsNothingAndExitsZero() {
        let output = run(["list", "--project", "Gamma"], reader: FiledMeetings.reader())

        #expect(output.status == 0)
        #expect(output.out.isEmpty)
        #expect(output.err.isEmpty)
        #expect(run(["list", "--tag", "travel", "--json"], reader: FiledMeetings.reader()).out == "[]\n")
    }

    @Test func listJSONRowsCarryProjectAndTags() throws {
        let output = run(["list", "--json"], reader: FiledMeetings.reader())

        let rows = try #require(try JSONSerialization.jsonObject(with: Data(output.out.utf8)) as? [[String: Any]])
        #expect(rows.count == 4)
        #expect(rows[0]["project"] as? String == "Alpha")
        #expect(rows[0]["tags"] as? [String] == ["budget", "hiring"])
        #expect(rows[3]["project"] == nil)
        #expect(rows[3]["tags"] == nil)
    }

    @Test func searchPrintsProjectAndTagLinesBeforeSnippets() {
        let reader = FiledMeetings.reader()
        let kickoff = id(FiledMeetings.kickoffID)
        let review = id(FiledMeetings.reviewID)
        let beta = id(FiledMeetings.betaID)

        #expect(run(["search", "budget"], reader: reader).out == """
            \(kickoff)  -  tag  budget
            \(beta)  -  tag  budget
            \(beta)  00:00:05  transcript  We reviewed the budget.

            """)
        #expect(run(["search", "alpha"], reader: reader).out == """
            \(kickoff)  -  title  Alpha kickoff
            \(kickoff)  -  project  Alpha
            \(review)  -  title  Alpha review
            \(review)  -  project  Alpha

            """)
    }

    @Test func listLogsTheCommandNameOnly() async {
        let sink = CapturingLogSink()

        await Log.withSinks(debug: true, sinks: [sink]) {
            _ = run(["list", "--project", "Alpha", "--tag", "budget"], reader: FiledMeetings.reader())
        }

        #expect(sink.lines == ["INFO meeting cli: list"])
    }

    @Test func everyCommandExitsZeroOnSuccess() async throws {
        let seeded = try await SeededMeetings()
        let commands = [
            ["list"], ["list", "--json"], ["transcript", "b52e04a1"], ["summary", northwind],
            ["search", "build"], ["search", "build", "--json"], ["search", "nothing matches this"],
        ]

        for arguments in commands {
            let output = run(arguments, on: seeded)
            #expect(output.status == 0, "\(arguments)")
            #expect(output.err.isEmpty, "\(arguments)")
        }
    }

    @Test func logsTheCommandNameOnly() async throws {
        let seeded = try await SeededMeetings()
        let sink = CapturingLogSink()

        await Log.withSinks(debug: true, sinks: [sink]) {
            _ = run(["search", "private words"], on: seeded)
        }

        #expect(sink.lines == ["INFO meeting cli: search"])
    }

    // MARK: Graph

    private typealias F = GraphFixtures
    private static let orlaID = UUID(uuidString: "6F1C0000-0000-4000-8000-000000000001")!
    private static let orlaNode = "person:6f1c0000-0000-4000-8000-000000000001"

    /// Two meetings in the last 90 days with Orla, one 120 days ago with Bram, and two Pims.
    private static let library = GraphLibrary([
        F.stored(start: F.day(-1), speakers: [F.speaker("Orla", person: orlaID)], project: "Harbour app", tags: ["roadmap"]),
        F.stored(start: F.day(-10), speakers: [F.speaker("Orla", person: orlaID)], tags: ["roadmap"]),
        F.stored(start: F.day(-120), speakers: [F.speaker("Bram", id: 2), F.speaker("Pim", id: 3)], tags: ["pim"]),
    ])

    private func graph(_ arguments: [String], library: GraphLibrary = library) -> Output {
        let cli = MeetingsCLI(
            reader: library, generator: generator, timeZone: utc,
            people: [F.person("Orla", id: Self.orlaID)], now: { F.now }
        )
        var out = ""
        var err = ""
        let status = cli.run(["graph"] + arguments, out: { out += $0 }, err: { err += $0 })
        return Output(status: status, out: out, err: err)
    }

    private func expected(range: GraphRange = .all, focus: String? = nil) throws -> String {
        let answer = try GraphQuery.run(
            reader: Self.library, people: [F.person("Orla", id: Self.orlaID)], range: range, focus: focus,
            now: F.now, calendar: F.calendar
        ).get()
        return String(decoding: try MeetingCoding.encoder().encode(answer), as: UTF8.self) + "\n"
    }

    @Test func graphPrintsTheJSONAndExitsZero() throws {
        let output = graph([])

        #expect(output.status == 0)
        #expect(output.err.isEmpty)
        #expect(output.out == (try expected()))
        #expect(output.out.contains(#""range":"all""#))
        #expect(graph(["--range", "90d"]).out == (try expected(range: .last90Days)))
        #expect(graph(["--range", "12m"]).out == (try expected(range: .last12Months)))
    }

    @Test func graphOptionsComeInEitherOrderAndATrailingJSONChangesNothing() throws {
        let focused = try expected(range: .last90Days, focus: Self.orlaNode)

        #expect(graph(["--range", "90d", "--focus", Self.orlaNode]).out == focused)
        #expect(graph(["--focus", Self.orlaNode, "--range", "90d"]).out == focused)
        #expect(graph(["--focus", "orla", "--range", "90d", "--json"]).out == focused)
        #expect(graph(["--json"]).out == (try expected()))
        #expect(focused.contains(#""focus":{"id":"\#(Self.orlaNode)""#))
    }

    @Test func graphFocusErrorsExit2WithOneLine() {
        expectOneErrorLine(graph(["--focus", "Nobody"]), #"no person, project or tag named "Nobody" in this range"#)
        expectOneErrorLine(
            graph(["--focus", "pim"]), #""pim" names 2 nodes: name:pim, tag:pim; pass one of the ids"#
        )
        // Bram's only meeting is outside the last 90 days.
        expectOneErrorLine(
            graph(["--range", "90d", "--focus", "Bram"]), #"no person, project or tag named "Bram" in this range"#
        )
    }

    @Test func graphUnreadableIndexExits2() {
        let output = graph([], library: GraphLibrary([], indexFails: true))

        #expect(output.status == 2)
        #expect(output.out.isEmpty)
        #expect(output.err.hasPrefix("could not read the meetings index: "))
    }

    @Test func usageListsGraph() async throws {
        let output = run(["frobnicate"], on: try await SeededMeetings())

        #expect(output.err.contains(
            "\n       mini-whisper meetings graph [--range all|12m|90d] [--focus <name-or-id>]\n"
        ))
    }

    @Test func graphLogsTheCommandNameOnly() async {
        let sink = CapturingLogSink()

        await Log.withSinks(debug: true, sinks: [sink]) {
            _ = graph(["--range", "90d", "--focus", "Orla"])
            _ = graph(["--focus", "Nobody"])
        }

        #expect(sink.lines == ["INFO meeting cli: graph", "INFO meeting cli: graph"])
    }
}
