import MWGraph
import Testing
@testable import MiniWhisper

/// The graph's figure and link sizes (design §5 Graph page › Figures, Links).
@Suite struct GraphFigureTests {
    @Test(arguments: [(0, 7.0), (1, 7.1), (4, 9.2), (9, 11.3), (16, 13.4), (100, 14.0)])
    func radiusGrowsWithTheSquareRootOfMeetingsWithin7And14(meetings: Int, radius: Double) {
        #expect(abs(Double(GraphFigure.radius(meetings: meetings)) - radius) < 0.0001)
    }

    @Test(arguments: [(1, 0.94), (2, 1.28), (5, 2.3), (6, 2.6), (30, 2.6)])
    func linkWidthGrowsWithWeightUpTo2Point6(weight: Int, width: Double) {
        #expect(abs(Double(GraphFigure.linkWidth(weight: weight)) - width) < 0.0001)
    }

    @Test func aFigureIsDrawnAt2Point15TimesItsRadius() {
        #expect(abs(Double(GraphFigure.size(radius: 10)) - 21.5) < 0.0001)
    }

    @Test func eachKindHasItsFilledSymbol() {
        #expect(GraphFigure.symbol(.person) == "person.fill")
        #expect(GraphFigure.symbol(.project) == "folder.fill")
        #expect(GraphFigure.symbol(.tag) == "lightbulb.fill")
        #expect(GraphFigure.meetingSymbol == "person.2.fill")
    }
}
