import MWGraph
import Testing
@testable import MiniWhisper

/// A Rising and fading row's figures and its spoken label (design §5 Interfaces › Graph page › Rising
/// and fading; R17, R37).
@Suite struct MoversPanelTests {
    private func mover(_ share: Double, _ before: Double, kind: NodeKind = .project) -> Mover {
        Mover(id: "project:field study", kind: kind, name: "Field study", share: share, shareBefore: before)
    }

    @Test func aRowReadsItsShareThenWhatItWas() {
        let figures = MoversPanel.figures(mover(0.3149, 0.118))
        #expect(figures.share == "31%")
        #expect(figures.before == "was 12%")
    }

    @Test func sharesRoundToWholePercents() {
        #expect(MoversPanel.figures(mover(0.226, 0.094)).share == "23%")
        #expect(MoversPanel.figures(mover(0.226, 0.094)).before == "was 9%")
        #expect(MoversPanel.figures(mover(0.05, 0)).before == "was 0%")
        #expect(MoversPanel.figures(mover(1, 0.5)).share == "100%")
    }

    @Test func aRowIsSpokenWithItsKindAndFigures() {
        #expect(MoversPanel.spoken(mover(0.31, 0.12)) == "Field study, project, 31% was 12%")
        #expect(MoversPanel.spoken(mover(0.08, 0.24, kind: .person)) == "Field study, person, 8% was 24%")
    }
}
