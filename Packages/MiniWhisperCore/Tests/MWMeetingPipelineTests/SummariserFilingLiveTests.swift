import Foundation
import Testing

import MWConfig
import MWMeetingPipeline
import MWMeetings
import MWTestSupport
import MWTranscription

/// Opt-in: one real summary per prompt, so it needs the network and a live Anthropic key, and a
/// plain `swift test` skips it (design v13 §7 Reply format fragility; plan Stage 15).
/// Command: `MW_INTEGRATION=1 ANTHROPIC_API_KEY=… swift test --filter SummariserFilingLiveTests`.
private let liveKey: String? = {
    guard ProcessInfo.processInfo.environment["MW_INTEGRATION"] == "1",
        let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !key.isEmpty
    else { return nil }
    return key
}()

@Suite struct SummariserFilingLiveTests {
    enum Prompt: String, CaseIterable, Sendable {
        /// The prompt file the app ships.
        case bundled
        /// A user's prompt asking for another format, which the filing rule must outlast.
        case customised
    }

    private struct FixedPrompt: SummaryPromptProviding {
        let text: String
        func summaryPrompt() throws -> String { text }
    }

    private static let request = FilingRequest(
        projects: [
            MeetingProject(name: "Northwind rollout", hint: "The Northwind customer launch: pricing, migration, demo."),
            MeetingProject(name: "Hiring 2027", hint: "Interviews, debriefs and headcount."),
        ],
        vocabulary: ["pricing", "migration", "onboarding", "demo"]
    )

    /// `App/Resources/default_summary_prompt.txt`, found from this file's path.
    private static func bundledPrompt(source: String = #filePath) throws -> String {
        let components = URL(fileURLWithPath: source).pathComponents
        let packages = try #require(components.firstIndex(of: "Packages"))
        let url = components.prefix(packages)
            .reduce(URL(fileURLWithPath: "/")) { $0.appendingPathComponent($1) }
            .appendingPathComponent("App/Resources/default_summary_prompt.txt")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static func text(of prompt: Prompt) throws -> String {
        switch prompt {
        case .bundled: try bundledPrompt()
        case .customised: "Write the meeting up as one numbered list of at most five points. No headings, no other text."
        }
    }

    @Test(.enabled(if: liveKey != nil), arguments: Prompt.allCases)
    func aRealSummaryCarriesItsFiling(_ prompt: Prompt) async throws {
        let summariser = Summariser(
            prompts: FixedPrompt(text: try Self.text(of: prompt)),
            client: AnthropicClient(apiKey: try #require(liveKey)),
            overrides: [:]
        )

        let outcome = try await summariser.run(MeetingFixtures.northwind(), filing: Self.request)

        guard case .ready(let summary, let subject, let filing) = outcome else {
            Issue.record("expected a summary, got \(outcome)")
            return
        }
        #expect(!summary.text.localizedCaseInsensitiveContains("<filing>"))
        #expect(!summary.text.localizedCaseInsensitiveContains("</filing>"))
        #expect(subject?.isEmpty == false)
        let reply = try #require(filing)
        let resolved = reply.resolved(for: Self.request, current: Self.request.projects ?? [], declined: [])
        #expect(!resolved.tags.isEmpty)
        #expect(resolved.tags.count <= 5)
        #expect(resolved.tags.allSatisfy { TagText.sanitised($0) == $0 })
        if let project = resolved.project {
            #expect(Self.request.projects?.contains { $0.name == project } == true)
        }
    }
}
