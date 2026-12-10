import Foundation
import MWGraph
import Testing
@testable import MiniWhisper

/// The line under the graph (design §5 Interfaces › Graph page › Hover).
@Suite struct GraphPanelTests {
    private let node = GraphNode(id: "name:orla", kind: .person, name: "Orla", meetings: 3, latest: .distantPast)

    @Test func atRestItInvitesAClickAndIn3DADrag() {
        #expect(GraphPanel.hoverLine(nil, linked: 0, three: false) == "Click a person or topic to see its meetings.")
        #expect(
            GraphPanel.hoverLine(nil, linked: 0, three: true)
                == "Drag to turn the graph. Click a person or topic to see its meetings."
        )
    }

    @Test func overANodeItDescribesTheNode() {
        #expect(GraphPanel.hoverLine(node, linked: 1, three: false) == "Orla · person · 3 meetings · linked to 1 other")
        #expect(GraphPanel.hoverLine(node, linked: 4, three: true) == "Orla · person · 3 meetings · linked to 4 others")
    }
}
