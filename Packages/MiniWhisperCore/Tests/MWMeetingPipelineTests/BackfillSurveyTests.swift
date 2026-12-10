import Foundation
import MWConfig
import MWMeetings
import MWSupport
import MWTestSupport
import MWUsage
import Testing

@testable import MWMeetingPipeline

@Suite struct BackfillSurveyTests {
    private static let projects = [MeetingProject(name: "Harbour", hint: "the pier rebuild")]
    /// Prices an input token at one dollar and an output token at nothing.
    private static let inputOnly = ["claude-sonnet-5-5_in": 1_000_000.0, "claude-sonnet-5-5_out": 0]

    private static func request(_ meeting: Meeting) -> FilingRequest {
        BackfillPrompt.request(for: meeting, projects: projects, vocabulary: ["billing"])
    }

    /// Kept, ended, summarised, no test call, never filed.
    private static func candidate(
        _ number: Int, summary: String? = "## Pier\n\n- Opens in May.", _ change: (inout Meeting) -> Void = { _ in }
    ) -> Meeting {
        var meeting = MeetingFixtures.make(
            id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012x", number))!,
            title: "Harbour sync \(number)"
        ).meeting
        meeting.endedAt = meeting.startedAt.addingTimeInterval(1800)
        meeting.summary = summary.map {
            Summary(text: $0, model: "claude-sonnet-5-5", createdAt: meeting.startedAt,
                    inputTokens: 0, outputTokens: 0, costUSD: 0)
        }
        change(&meeting)
        return meeting
    }

    private static func survey(_ meetings: [Meeting], overrides: [String: Double] = inputOnly) -> BackfillSurvey {
        BackfillSurvey(meetings: meetings, request: request, overrides: overrides)
    }

    @Test(arguments: ["test call", "no end", "no summary", "asked", "project", "tags"])
    func eachBrokenClauseOfR22LeavesAMeetingOut(_ clause: String) {
        let broken = Self.candidate(2) { meeting in
            switch clause {
            case "test call": meeting.test = TestCallTag(scenarioID: "standup", revision: 1, scenarioTitle: "Standup")
            case "no end": meeting.endedAt = nil
            case "no summary": meeting.summary = nil
            case "asked": meeting.updateFiling(MeetingFiling(asked: true))
            case "project": meeting.updateFiling(MeetingFiling(project: "Harbour"))
            default: meeting.updateFiling(MeetingFiling(tags: ["budget"]))
            }
        }
        let first = Self.candidate(1), last = Self.candidate(3)

        #expect(Self.survey([first, broken, last]).candidates == [first.id, last.id])
    }

    @Test func aHandSetProjectIsLeftOutAndAHandClearedOneKept() {
        let set = Self.candidate(1) { meeting in
            var filing = MeetingFiling()
            filing.setProject("Harbour")
            meeting.updateFiling(filing)
        }
        let cleared = Self.candidate(2) { meeting in
            var filing = MeetingFiling(project: "Harbour")
            filing.clearProject()
            meeting.updateFiling(filing)
        }

        #expect(Self.survey([set, cleared]).candidates == [cleared.id])
    }

    @Test func unsummarisedCountsEndedNonTestMeetingsWithNoSummaryProjectOrTags() {
        let meetings = [
            Self.candidate(1, summary: nil),
            Self.candidate(2, summary: nil) { $0.updateFiling(MeetingFiling(asked: true)) },
            Self.candidate(3, summary: nil) {
                $0.test = TestCallTag(scenarioID: "standup", revision: 1, scenarioTitle: "Standup")
            },
            Self.candidate(4, summary: nil) { $0.endedAt = nil },
            Self.candidate(5, summary: nil) { $0.updateFiling(MeetingFiling(project: "Harbour")) },
            Self.candidate(6, summary: nil) { $0.updateFiling(MeetingFiling(tags: ["budget"])) },
            Self.candidate(7),
        ]
        let survey = Self.survey(meetings)

        #expect(survey.unsummarised == 2)
        #expect(survey.candidates == [meetings[6].id])
    }

    @Test func theEstimateCountsACeilingThirdOfEachRequestsCharactersAsInputTokens() {
        let candidates = [Self.candidate(1), Self.candidate(2, summary: String(repeating: "x", count: 70_000))]
        let filed = Self.candidate(3) { $0.updateFiling(MeetingFiling(tags: ["budget"])) }
        let expected = candidates.reduce(0) { total, meeting in
            let request = Self.request(meeting)
            let characters = BackfillPrompt.system(request).count + BackfillPrompt.user(meeting, request).count
            return total + (characters + 2) / 3
        }
        // The long summary alone is cut to 60,000 characters, so over 20,000 tokens.
        #expect(expected > 20_000)

        #expect(Self.survey(candidates + [filed]).estimateUSD == Double(expected))
    }

    @Test func theEstimateCountsEightyOutputTokensACandidate() {
        let outputOnly = ["claude-sonnet-5-5_in": 0, "claude-sonnet-5-5_out": 1_000_000.0]
        let meetings = [Self.candidate(1), Self.candidate(2), Self.candidate(3, summary: nil)]

        #expect(Self.survey(meetings, overrides: outputOnly).estimateUSD == 160)
    }

    @Test func theEstimateIsPricedAtTheSummaryRates() {
        let meeting = Self.candidate(1)
        let request = Self.request(meeting)
        let characters = BackfillPrompt.system(request).count + BackfillPrompt.user(meeting, request).count
        let tokens = TokenUsage(inputTokens: (characters + 2) / 3, outputTokens: 80)

        #expect(Self.survey([meeting], overrides: [:]).estimateUSD
            == Pricing.meetingCost(engine: meeting.engine, seconds: 0, tokens: tokens, overrides: [:]))
    }

    @Test func noCandidateCostsNothing() {
        #expect(Self.survey([]) == BackfillSurvey(candidates: [], unsummarised: 0, estimateUSD: 0))
    }
}
