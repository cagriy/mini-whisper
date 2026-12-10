import Foundation
import Testing

import MWGraph

@Suite struct GraphLayoutTests {
    private static let canvas = GraphSize(width: 672, height: 430)

    /// 24 nodes with long labels: the densest whole view the page draws.
    private static let dense: [LayoutNode] = (0..<24).map { index in
        LayoutNode(
            id: "node:\(index)",
            label: GraphSize(width: 100 + Double((index * 7) % 31), height: 14),
            radius: 7 + Double((index * 5) % 8))
    }

    private static let denseLinks: [GraphLink] = (0..<24).flatMap { index -> [GraphLink] in
        let next = (index + 1) % 24, skip = (index + 5) % 24
        return [link("node:\(index)", "node:\(next)", meetings: 1 + index % 4),
                link("node:\(index)", "node:\(skip)", meetings: 1)]
    }

    private static func link(_ a: String, _ b: String, meetings: Int) -> GraphLink {
        GraphLink(a: min(a, b), b: max(a, b), meetings: meetings)
    }

    private static func node(_ id: String) -> LayoutNode {
        LayoutNode(id: id, label: GraphSize(width: 60, height: 14), radius: 9)
    }

    /// Two groups of five, each fully linked inside, none across.
    private static let clusters: (nodes: [LayoutNode], links: [GraphLink], groups: [[String]]) = {
        let groups = [(0..<5).map { "a:\($0)" }, (0..<5).map { "b:\($0)" }]
        // Interleaved, so the seeded start does not already separate them.
        let nodes = (0..<5).flatMap { [node(groups[0][$0]), node(groups[1][$0])] }
        var links: [GraphLink] = []
        for group in groups {
            for i in group.indices { for j in group.indices where i < j { links.append(link(group[i], group[j], meetings: 3)) } }
        }
        return (nodes, links, groups)
    }()

    private static func distance(_ p: GraphPoint, _ q: GraphPoint) -> Double {
        ((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y) + (p.z - q.z) * (p.z - q.z)).squareRoot()
    }

    private static func boxes(_ nodes: [LayoutNode], at points: [String: GraphPoint]) throws -> [GraphRect] {
        try nodes.map { $0.box(at: try #require(points[$0.id])) }
    }

    private static func meanDistances(_ points: [String: GraphPoint], groups: [[String]]) throws -> (linked: Double, unlinked: Double) {
        var linked: [Double] = [], unlinked: [Double] = []
        let all = groups.flatMap { $0 }
        for i in all.indices {
            for j in all.indices where i < j {
                let d = distance(try #require(points[all[i]]), try #require(points[all[j]]))
                if groups.contains(where: { $0.contains(all[i]) && $0.contains(all[j]) }) { linked.append(d) } else { unlinked.append(d) }
            }
        }
        return (linked.reduce(0, +) / Double(linked.count), unlinked.reduce(0, +) / Double(unlinked.count))
    }

    // MARK: settle2D

    @Test func sameInputGivesSameOutput() {
        let first = GraphLayout.settle2D(Self.dense, links: Self.denseLinks, size: Self.canvas)
        let second = GraphLayout.settle2D(Self.dense, links: Self.denseLinks, size: Self.canvas)
        #expect(first == second)
        #expect(first.count == 24)
        #expect(GraphLayout.settle3D(Self.dense, links: Self.denseLinks) == GraphLayout.settle3D(Self.dense, links: Self.denseLinks))
    }

    @Test(arguments: [GraphSize(width: 672, height: 430), GraphSize(width: 600, height: 384), GraphSize(width: 736, height: 471)])
    func everyLabelBoxStaysInsideTheSize(size: GraphSize) throws {
        let points = GraphLayout.settle2D(Self.dense, links: Self.denseLinks, size: size)
        for box in try Self.boxes(Self.dense, at: points) {
            #expect(box.minX >= 0 && box.minY >= 0 && box.maxX <= size.width && box.maxY <= size.height, "\(box)")
        }
    }

    @Test(arguments: [GraphSize(width: 672, height: 430), GraphSize(width: 600, height: 384), GraphSize(width: 736, height: 471)])
    func noTwoLabelBoxesOverlap(size: GraphSize) throws {
        let points = GraphLayout.settle2D(Self.dense, links: Self.denseLinks, size: size)
        let boxes = try Self.boxes(Self.dense, at: points)
        for i in boxes.indices {
            for j in boxes.indices where i < j {
                #expect(!boxes[i].overlaps(boxes[j]), "\(Self.dense[i].id) overlaps \(Self.dense[j].id)")
            }
        }
    }

    @Test func noOverlapWithoutLinksEither() throws {
        let points = GraphLayout.settle2D(Self.dense, links: [], size: Self.canvas)
        let boxes = try Self.boxes(Self.dense, at: points)
        for i in boxes.indices { for j in boxes.indices where i < j { #expect(!boxes[i].overlaps(boxes[j])) } }
    }

    @Test func pointsAreFlat() {
        let points = GraphLayout.settle2D(Self.dense, links: Self.denseLinks, size: Self.canvas)
        #expect(points.values.allSatisfy { $0.z == 0 })
    }

    @Test func linkedNodesSitCloserThanUnlinkedIn2D() throws {
        let points = GraphLayout.settle2D(Self.clusters.nodes, links: Self.clusters.links, size: Self.canvas)
        let mean = try Self.meanDistances(points, groups: Self.clusters.groups)
        #expect(mean.linked < mean.unlinked)
    }

    @Test func noNodesGiveNoPointsAndOneNodeStaysInside() throws {
        #expect(GraphLayout.settle2D([], links: [], size: Self.canvas).isEmpty)
        #expect(GraphLayout.settle3D([], links: []).isEmpty)
        let only = Self.dense[0]
        let point = try #require(GraphLayout.settle2D([only], links: [], size: Self.canvas)[only.id])
        let box = only.box(at: point)
        #expect(box.minX >= 0 && box.minY >= 0 && box.maxX <= 672 && box.maxY <= 430)
    }

    @Test func linksToAbsentNodesAreIgnored() {
        let nodes = Array(Self.dense.prefix(3))
        let points = GraphLayout.settle2D(nodes, links: [Self.link("node:0", "node:99", meetings: 5)], size: Self.canvas)
        #expect(Set(points.keys) == Set(nodes.map(\.id)))
    }

    @Test func labelBoxHoldsTheFigureAndTheLabelUnderIt() {
        let node = LayoutNode(id: "n", label: GraphSize(width: 80, height: 14), radius: 10)
        let box = node.box(at: GraphPoint(x: 100, y: 100))
        #expect(box.minY < 100 - 10 && box.maxY > 100 + 10 + 14)
        #expect(box.minX < 100 - 40 && box.maxX > 100 + 40)
        #expect(box.minX + box.maxX == 200)
    }

    @Test func boxesTouchingAtAnEdgeDoNotOverlap() {
        let a = GraphRect(minX: 0, minY: 0, maxX: 10, maxY: 10)
        #expect(!a.overlaps(GraphRect(minX: 10, minY: 0, maxX: 20, maxY: 10)))
        #expect(a.overlaps(GraphRect(minX: 9, minY: 9, maxX: 20, maxY: 20)))
    }

    // MARK: settle3D

    @Test func threeDPointsLieWithinTheSpace() {
        let points = GraphLayout.settle3D(Self.dense, links: Self.denseLinks)
        #expect(points.count == 24)
        let r = GraphLayout.spaceRadius, s = GraphLayout.spaceStretch
        for point in points.values {
            let x = point.x / s.x, y = point.y / s.y, z = point.z / s.z
            #expect((x * x + y * y + z * z).squareRoot() <= r + 1e-9)
        }
        #expect(points.values.contains { $0.z != 0 })
    }

    @Test func linkedNodesSitCloserThanUnlinkedIn3D() throws {
        let points = GraphLayout.settle3D(Self.clusters.nodes, links: Self.clusters.links)
        let mean = try Self.meanDistances(points, groups: Self.clusters.groups)
        #expect(mean.linked < mean.unlinked)
    }

    // MARK: orbit and sphere

    @Test(arguments: [1, 2, 5, 12])
    func orbitSpacesPointsEvenlyOverThreeHundredDegrees(count: Int) {
        let points = GraphLayout.orbit(count: count, radius: 104)
        #expect(points.count == count)
        let step = 300.0 / Double(count)
        for (index, point) in points.enumerated() {
            #expect(abs((point.x * point.x + point.y * point.y).squareRoot() - 104) < 1e-9)
            #expect(point.z == 0)
            // Screen angle, y down: 90° is straight below the centre.
            var degrees = atan2(point.y, point.x) * 180 / .pi
            if degrees < 0 { degrees += 360 }
            let expected = (120 + (Double(index) + 0.5) * step).truncatingRemainder(dividingBy: 360)
            #expect(abs(degrees - expected) < 1e-6)
        }
    }

    @Test(arguments: [1, 2, 5, 12])
    func orbitLeavesTheSectorBelowTheCentreClear(count: Int) {
        for point in GraphLayout.orbit(count: count, radius: 132) {
            let fromStraightDown = acos(max(-1, min(1, point.y / 132))) * 180 / .pi
            #expect(fromStraightDown >= 30 + 150.0 / Double(count) - 1e-6)
        }
        #expect(GraphLayout.orbit(count: 0, radius: 104).isEmpty)
    }

    @Test(arguments: [1, 2, 7, 12])
    func sphereGivesCountDistinctPointsAtRadius(count: Int) {
        let points = GraphLayout.sphere(count: count, radius: 120)
        #expect(points.count == count)
        for point in points {
            #expect(abs((point.x * point.x + point.y * point.y + point.z * point.z).squareRoot() - 120) < 1e-9)
        }
        for i in points.indices { for j in points.indices where i < j { #expect(Self.distance(points[i], points[j]) > 1) } }
        #expect(GraphLayout.sphere(count: 0, radius: 120).isEmpty)
    }
}
