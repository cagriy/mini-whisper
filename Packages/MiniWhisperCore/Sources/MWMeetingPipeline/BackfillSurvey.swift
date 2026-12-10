import Foundation
import MWMeetings
import MWSupport
import MWUsage

/// What a Tag older meetings run would do, read before it starts (R22, R25).
public struct BackfillSurvey: Sendable, Equatable {
    /// Meetings awaiting filing, in the order given.
    public let candidates: [UUID]
    /// Ended, non-test meetings with no summary and nothing filed: left out of a run.
    public let unsummarised: Int
    public let estimateUSD: Double

    /// A request's output: the filing block alone.
    private static let outputTokens = 80

    public init(candidates: [UUID], unsummarised: Int, estimateUSD: Double) {
        self.candidates = candidates
        self.unsummarised = unsummarised
        self.estimateUSD = estimateUSD
    }

    /// `meetings` are the kept ones; `request` builds a candidate's request as a run would. Each
    /// request's input is estimated at a token for every three characters, rounded up.
    public init(meetings: [Meeting], request: (Meeting) -> FilingRequest, overrides: [String: Double]) {
        let candidates = meetings.filter(\.awaitsFiling)
        let unsummarised = meetings.count { meeting in
            meeting.test == nil && meeting.endedAt != nil && meeting.summary == nil
                && meeting.filing?.project == nil && (meeting.filing?.tags ?? []).isEmpty
        }
        let estimate = candidates.reduce(0.0) { total, meeting in
            let filing = request(meeting)
            let characters = BackfillPrompt.system(filing).count + BackfillPrompt.user(meeting, filing).count
            let tokens = TokenUsage(inputTokens: (characters + 2) / 3, outputTokens: Self.outputTokens)
            return total + Pricing.meetingCost(engine: meeting.engine, seconds: 0, tokens: tokens, overrides: overrides)
        }
        self.init(candidates: candidates.map(\.id), unsummarised: unsummarised, estimateUSD: estimate)
    }
}
