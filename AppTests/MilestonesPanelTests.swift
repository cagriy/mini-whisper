import Foundation
import MWStats
import Testing
@testable import MiniWhisper

@MainActor
@Suite struct MilestonesPanelTests {
    private let english = Locale(identifier: "en_US")

    @Test(arguments: [
        (NextMilestone(ladder: .meetings, step: 25, total: 21), "21 of 25"),
        (NextMilestone(ladder: .meetings, step: 1, total: 0), "0 of 1"),
        (NextMilestone(ladder: .dictations, step: 100, total: 1), "1 of 100"),
        (NextMilestone(ladder: .words, step: 250_000, total: 142_600), "142.6k of 250k"),
        (NextMilestone(ladder: .words, step: 250_000, total: 249_960), "249.9k of 250k"),
        (NextMilestone(ladder: .hours, step: 1, total: 2_400.0 / 3_600), "40 m of 1 h"),
        (NextMilestone(ladder: .hours, step: 25, total: 13.2), "13.2 h of 25 h"),
        (NextMilestone(ladder: .hours, step: 25, total: 89_892.0 / 3_600), "24.9 h of 25 h"),
        (NextMilestone(ladder: .hours, step: 10, total: 3_900.0 / 3_600), "1 h 5 m of 10 h"),
        (NextMilestone(ladder: .streak, step: 7, total: 2, best: 5), "2 of 7 · best 5"),
        (NextMilestone(ladder: .streak, step: 7, total: 5), "5 of 7"),
        (NextMilestone(ladder: .streak, step: 7, total: 0, best: 5), "0 of 7 · best 5"),
    ])
    func progressReadsPerLadder(_ next: NextMilestone, _ expected: String) {
        #expect(MilestonesPanel.progress(next, locale: english) == expected)
    }

    @Test func titlesUseTheReachedWording() {
        #expect(MilestonesPanel.title(.meetings, 1, locale: english) == "First meeting")
        #expect(MilestonesPanel.title(.meetings, 25, locale: english) == "25 meetings")
        #expect(MilestonesPanel.title(.hours, 1, locale: english) == "First hour recorded")
        #expect(MilestonesPanel.title(.hours, 25, locale: english) == "25 hours recorded")
        #expect(MilestonesPanel.title(.words, 250_000, locale: english) == "250,000 words")
        #expect(MilestonesPanel.title(.words, 1_000_000, locale: english) == "1 million words")
        #expect(MilestonesPanel.title(.dictations, 1, locale: english) == "First dictation")
        #expect(MilestonesPanel.title(.dictations, 100, locale: english) == "100 dictations")
        #expect(MilestonesPanel.title(.streak, 7, locale: english) == "7-day streak")
        #expect(MilestonesPanel.title(.streak, 100, locale: english) == "100-day streak")
    }

    @Test func aReachedMilestoneIsTitledAsBefore() {
        #expect(MilestonesPanel.title(Milestone(ladder: .words, value: 1_000_000, day: "2026-01-01")) == "1 million words")
    }

    @Test func eachMeterIsOneSpokenLine() {
        #expect(
            MilestonesPanel.spoken(NextMilestone(ladder: .meetings, step: 25, total: 21), locale: english)
                == "Next milestone 25 meetings: 21 of 25"
        )
        #expect(
            MilestonesPanel.spoken(NextMilestone(ladder: .streak, step: 7, total: 2, best: 5), locale: english)
                == "Next milestone 7-day streak: 2 of 7, best 5 days"
        )
        #expect(
            MilestonesPanel.spoken(NextMilestone(ladder: .streak, step: 7, total: 0, best: 1), locale: english)
                .hasSuffix(", best 1 day")
        )
    }
}
