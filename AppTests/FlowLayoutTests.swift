import CoreGraphics
import Testing
@testable import MiniWhisper

/// Where `FlowLayout` puts its items: leading lines by default, and the word cloud's centred lines whose
/// items share a baseline (design §5 Interfaces › Graph page › Words).
@Suite struct FlowLayoutTests {
    private func item(_ width: CGFloat, _ height: CGFloat = 20, baseline: CGFloat = 15) -> FlowLayout.Item {
        FlowLayout.Item(size: CGSize(width: width, height: height), baseline: baseline)
    }

    @Test func itemsRunFromTheLeadingEdgeAndWrapWhereTheNextWouldNotFit() {
        let frames = FlowLayout(spacing: 6).arrange([item(40), item(40), item(40)], width: 100)
        #expect(frames.map(\.origin) == [CGPoint(x: 0, y: 0), CGPoint(x: 46, y: 0), CGPoint(x: 0, y: 26)])
    }

    @Test func linesMayBeSpacedApartFromItems() {
        let frames = FlowLayout(spacing: 14, lineSpacing: 2).arrange([item(60), item(60)], width: 100)
        #expect(frames.map(\.origin) == [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 22)])
    }

    @Test func centredLinesShareWhatIsLeftOfTheWidth() {
        let frames = FlowLayout(spacing: 6, centred: true).arrange([item(40), item(40), item(30)], width: 100)
        // Line one is 86 wide, line two 30.
        #expect(frames.map(\.origin) == [CGPoint(x: 7, y: 0), CGPoint(x: 53, y: 0), CGPoint(x: 35, y: 26)])
    }

    @Test func itemsOnALineMayShareTheirBaseline() {
        let layout = FlowLayout(spacing: 6, lineSpacing: 2, baselines: true)
        let frames = layout.arrange(
            [item(30, 34, baseline: 27), item(30, 18, baseline: 14), item(80, 18, baseline: 14)], width: 100
        )
        #expect(frames.map(\.origin) == [CGPoint(x: 0, y: 0), CGPoint(x: 36, y: 13), CGPoint(x: 0, y: 36)])
    }
}
