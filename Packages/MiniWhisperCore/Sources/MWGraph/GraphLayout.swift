import Foundation

/// A position on the graph. `y` grows downwards, as on screen; `z` grows towards the viewer and is 0 in 2D.
public struct GraphPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double = 0) {
        self.x = x
        self.y = y
        self.z = z
    }
}

public struct GraphSize: Sendable, Equatable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct GraphRect: Sendable, Equatable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    /// Boxes that only touch at an edge do not overlap.
    public func overlaps(_ other: GraphRect) -> Bool {
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }
}

/// A node to place: its figure's half size and its measured label, drawn centred under the figure.
public struct LayoutNode: Sendable, Equatable {
    public let id: String
    public let label: GraphSize
    /// Half the figure's drawn size.
    public let radius: Double

    static let margin = 6.0
    static let sideMargin = 8.0

    public init(id: String, label: GraphSize, radius: Double) {
        self.id = id
        self.label = label
        self.radius = radius
    }

    /// The space the node keeps clear: the figure around `point`, then the label under it, its top
    /// `radius + 6` below the point.
    public func box(at point: GraphPoint) -> GraphRect {
        let half = halfWidth
        return GraphRect(minX: point.x - half, minY: point.y - above, maxX: point.x + half, maxY: point.y + below)
    }

    var halfWidth: Double { max(radius, label.width / 2) + Self.sideMargin }
    var above: Double { radius + Self.margin }
    var below: Double { radius + Self.margin + label.height + Self.margin }
}

/// Settled positions for the Graph page, ported from the accepted mockup's script: the same input always
/// gives the same picture, because the start is laid on a golden-angle spiral by index, not drawn at random.
public enum GraphLayout {
    /// 3D points are settled inside a ball of this radius, then stretched by `spaceStretch` to fill the
    /// 672 × 430 reference canvas. Scale both by `width / 672` for another canvas.
    public static let spaceRadius = 165.0
    public static let spaceStretch = GraphPoint(x: 1.55, y: 1.1, z: 1.15)

    static let iterations2D = 520
    static let iterations3D = 380
    static let goldenAngle = Double.pi * (3 - 5.0.squareRoot())
    /// The 2D forces run on a horizontally squeezed plane, so the settled graph spreads wider than tall.
    static let aspect = 1.45
    static let resolvePasses = 100
    /// Clearance added when boxes are moved apart, so neighbours never share an edge.
    static let gap = 0.5

    /// Canvas coordinates, origin top left: every label box inside `size`, no two overlapping.
    public static func settle2D(_ nodes: [LayoutNode], links: [GraphLink], size: GraphSize) -> [String: GraphPoint] {
        let n = nodes.count
        guard n > 0 else { return [:] }
        let width = size.width, height = size.height
        let cx = width / 2, cy = height / 2 - 6, ax = aspect
        let k = (width * height / Double(n)).squareRoot() * 0.78
        let springs = resolve(links, in: nodes)

        var x = [Double](repeating: 0, count: n), y = x, fx = x, fy = x
        let halfW = nodes.map(\.halfWidth), above = nodes.map(\.above), below = nodes.map(\.below)
        for i in 0..<n {
            let angle = Double(i) * goldenAngle, d = 20 + 30 * Double(i).squareRoot()
            x[i] = cx + cos(angle) * d * ax
            y[i] = cy + sin(angle) * d
        }

        for it in 0..<iterations2D {
            let cool = 1 - Double(it) / Double(iterations2D), temp = 0.4 + 46 * cool * cool.squareRoot()
            for i in 0..<n {
                fx[i] = (cx - x[i]) / ax * 0.035
                fy[i] = (cy - y[i]) * 0.035
            }
            for i in 0..<n {
                for j in (i + 1)..<n {
                    let dx = (x[i] - x[j]) / ax, dy = y[i] - y[j]
                    let d = max((dx * dx + dy * dy).squareRoot(), 6), f = k * k / d / d / d
                    fx[i] += dx * f; fy[i] += dy * f
                    fx[j] -= dx * f; fy[j] -= dy * f
                }
            }
            for s in springs {
                let dx = (x[s.b] - x[s.a]) / ax, dy = y[s.b] - y[s.a]
                let d = (dx * dx + dy * dy).squareRoot(), f = d / (k * k) * s.pull
                fx[s.a] += dx * f; fy[s.a] += dy * f
                fx[s.b] -= dx * f; fy[s.b] -= dy * f
            }
            for i in 0..<n {
                let len = (fx[i] * fx[i] + fy[i] * fy[i]).squareRoot()
                guard len > 0 else { continue }
                let step = min(len * 14, temp)
                x[i] += fx[i] / len * step * ax
                y[i] += fy[i] / len * step
            }
            for _ in 0..<3 { _ = separate(&x, &y, halfW, above, below, gap: 0) }
            clamp(&x, &y, halfW, above, below, size)
        }

        // The forces only push labels apart. Nudging usually finishes the job; on a crowded canvas, where
        // the walls keep handing overlaps back, every box is placed again in rank order, and when even that
        // leaves one without room, the boxes are set in rows.
        var clean = false
        for _ in 0..<resolvePasses {
            if !separate(&x, &y, halfW, above, below, gap: gap) { clean = true; break }
            clamp(&x, &y, halfW, above, below, size)
        }
        if !clean, !legalize(&x, &y, halfW, above, below, size) { shelve(&x, &y, halfW, above, below, size) }

        var points: [String: GraphPoint] = [:]
        for i in 0..<n { points[nodes[i].id] = GraphPoint(x: x[i], y: y[i]) }
        return points
    }

    /// Points around the origin in the 672-pt reference space, inside the stretched ball.
    public static func settle3D(_ nodes: [LayoutNode], links: [GraphLink]) -> [String: GraphPoint] {
        let n = nodes.count
        guard n > 0 else { return [:] }
        let k = pow(4.19 * 150 * 150 * 150 / Double(n), 1.0 / 3) * 0.8
        let springs = resolve(links, in: nodes)

        var x = [Double](repeating: 0, count: n), y = x, z = x, fx = x, fy = x, fz = x
        for (i, point) in sphere(count: n, radius: 90).enumerated() {
            x[i] = point.x; y[i] = point.y; z[i] = point.z
        }

        for it in 0..<iterations3D {
            let cool = 1 - Double(it) / Double(iterations3D), temp = 0.4 + 34 * cool * cool.squareRoot()
            for i in 0..<n {
                fx[i] = -x[i] * 0.03; fy[i] = -y[i] * 0.03; fz[i] = -z[i] * 0.03
            }
            for i in 0..<n {
                for j in (i + 1)..<n {
                    let dx = x[i] - x[j], dy = y[i] - y[j], dz = z[i] - z[j]
                    let d = max((dx * dx + dy * dy + dz * dz).squareRoot(), 6), f = k * k / d / d / d
                    fx[i] += dx * f; fy[i] += dy * f; fz[i] += dz * f
                    fx[j] -= dx * f; fy[j] -= dy * f; fz[j] -= dz * f
                }
            }
            for s in springs {
                let dx = x[s.b] - x[s.a], dy = y[s.b] - y[s.a], dz = z[s.b] - z[s.a]
                let d = (dx * dx + dy * dy + dz * dz).squareRoot(), f = d / (k * k) * s.pull
                fx[s.a] += dx * f; fy[s.a] += dy * f; fz[s.a] += dz * f
                fx[s.b] -= dx * f; fy[s.b] -= dy * f; fz[s.b] -= dz * f
            }
            for i in 0..<n {
                let len = (fx[i] * fx[i] + fy[i] * fy[i] + fz[i] * fz[i]).squareRoot()
                guard len > 0 else { continue }
                let step = min(len * 14, temp)
                x[i] += fx[i] / len * step; y[i] += fy[i] / len * step; z[i] += fz[i] / len * step
                let r = (x[i] * x[i] + y[i] * y[i] + z[i] * z[i]).squareRoot()
                if r > spaceRadius {
                    let s = spaceRadius / r
                    x[i] *= s; y[i] *= s; z[i] *= s
                }
            }
        }

        var points: [String: GraphPoint] = [:]
        for i in 0..<n {
            points[nodes[i].id] = GraphPoint(x: x[i] * spaceStretch.x, y: y[i] * spaceStretch.y, z: z[i] * spaceStretch.z)
        }
        return points
    }

    /// The focus view's neighbours around the centre, evenly over 300°, leaving the 60° below the centre free
    /// for its name. The first point sits just past that sector on the left, the rest go round over the top.
    public static func orbit(count: Int, radius: Double) -> [GraphPoint] {
        guard count > 0 else { return [] }
        let step = 300.0 / Double(count)
        return (0..<count).map { i in
            let angle = (120 + (Double(i) + 0.5) * step) * .pi / 180
            return GraphPoint(x: cos(angle) * radius, y: sin(angle) * radius)
        }
    }

    /// A Fibonacci sphere: `count` points spread evenly over a sphere of `radius` round the origin.
    public static func sphere(count: Int, radius: Double) -> [GraphPoint] {
        guard count > 0 else { return [] }
        return (0..<count).map { i in
            let height = 1 - 2 * (Double(i) + 0.5) / Double(count)
            let ring = (1 - height * height).squareRoot(), angle = Double(i) * goldenAngle
            return GraphPoint(x: cos(angle) * ring * radius, y: height * radius, z: sin(angle) * ring * radius)
        }
    }

    // MARK: Internals

    private struct Spring {
        let a: Int, b: Int, pull: Double
    }

    private static func resolve(_ links: [GraphLink], in nodes: [LayoutNode]) -> [Spring] {
        var index: [String: Int] = [:]
        for (i, node) in nodes.enumerated() where index[node.id] == nil { index[node.id] = i }
        return links.compactMap { link in
            guard let a = index[link.a], let b = index[link.b], a != b else { return nil }
            return Spring(a: a, b: b, pull: 0.22 + 0.07 * Double(min(link.meetings, 6)))
        }
    }

    /// Pushes every overlapping pair of boxes apart, each half the way, along the cheaper axis
    /// (sideways is favoured: labels are wide). Returns whether any pair overlapped.
    private static func separate(_ x: inout [Double], _ y: inout [Double], _ halfW: [Double],
                                 _ above: [Double], _ below: [Double], gap: Double) -> Bool {
        var moved = false
        let n = x.count
        for i in 0..<n {
            for j in (i + 1)..<n {
                let ox = halfW[i] + halfW[j] - abs(x[i] - x[j])
                let ci = y[i] + (below[i] - above[i]) / 2, cj = y[j] + (below[j] - above[j]) / 2
                let oy = (above[i] + below[i] + above[j] + below[j]) / 2 - abs(ci - cj)
                guard ox > 0, oy > 0 else { continue }
                moved = true
                if ox * 0.6 < oy {
                    let s = (x[i] < x[j] ? -1.0 : 1.0) * (ox + gap) / 2
                    x[i] += s; x[j] -= s
                } else {
                    let s = (ci < cj ? -1.0 : 1.0) * (oy + gap) / 2
                    y[i] += s; y[j] -= s
                }
            }
        }
        return moved
    }

    /// Each box, heaviest first, takes the free spot nearest where the forces left it. Candidates line a box
    /// up with a wall or against an earlier box on each axis; any free spot can slide to one of them, so a box
    /// stays where it is only when the canvas has no room left for it. Returns whether every box found room.
    private static func legalize(_ x: inout [Double], _ y: inout [Double], _ halfW: [Double],
                                 _ above: [Double], _ below: [Double], _ size: GraphSize) -> Bool {
        let n = x.count
        var xs: [Double] = [], ys: [Double] = [], placedAll = true
        xs.reserveCapacity(2 * n + 3)
        ys.reserveCapacity(2 * n + 3)
        for i in 0..<n {
            let loX = halfW[i], hiX = size.width - halfW[i], loY = above[i], hiY = size.height - below[i]
            guard loX <= hiX, loY <= hiY else { placedAll = false; continue }
            xs.removeAll(keepingCapacity: true)
            ys.removeAll(keepingCapacity: true)
            xs += [x[i], loX, hiX]
            ys += [y[i], loY, hiY]
            for j in 0..<i {
                xs += [x[j] - halfW[j] - halfW[i] - gap, x[j] + halfW[j] + halfW[i] + gap]
                ys += [y[j] - above[j] - below[i] - gap, y[j] + below[j] + above[i] + gap]
            }
            var best: (x: Double, y: Double)?, bestDistance = Double.infinity
            for cx in xs where cx >= loX && cx <= hiX {
                for cy in ys where cy >= loY && cy <= hiY {
                    let distance = (cx - x[i]) * (cx - x[i]) + (cy - y[i]) * (cy - y[i])
                    guard distance < bestDistance else { continue }
                    var free = true
                    for j in 0..<i where abs(cx - x[j]) < halfW[i] + halfW[j]
                        && cy - above[i] < y[j] + below[j] && y[j] - above[j] < cy + below[i] {
                        free = false
                        break
                    }
                    if free { best = (cx, cy); bestDistance = distance }
                }
            }
            if let best { x[i] = best.x; y[i] = best.y } else { placedAll = false }
        }
        return placedAll
    }

    /// Rows in reading order, spread evenly over the canvas. Left as they are if the rows do not fit.
    private static func shelve(_ x: inout [Double], _ y: inout [Double], _ halfW: [Double],
                               _ above: [Double], _ below: [Double], _ size: GraphSize) {
        let order = x.indices.sorted { (y[$0], x[$0], $0) < (y[$1], x[$1], $1) }
        var rows: [[Int]] = [[]], rowWidth = 0.0
        for i in order {
            let width = 2 * halfW[i] + gap
            if rowWidth + width > size.width, !rows[rows.count - 1].isEmpty {
                rows.append([])
                rowWidth = 0
            }
            rows[rows.count - 1].append(i)
            rowWidth += width
        }
        let heights = rows.map { row in row.map { above[$0] + below[$0] + gap }.max() ?? 0 }
        let total = heights.reduce(0, +)
        guard total <= size.height else { return }
        let rowSpare = (size.height - total) / Double(rows.count + 1)
        var top = rowSpare
        for (row, height) in zip(rows, heights) {
            let members = row.sorted { (x[$0], $0) < (x[$1], $1) }
            let widths = members.map { 2 * halfW[$0] + gap }
            let spare = (size.width - widths.reduce(0, +)) / Double(members.count + 1)
            var left = spare
            for (i, width) in zip(members, widths) {
                x[i] = left + width / 2
                y[i] = top + (height - above[i] - below[i]) / 2 + above[i]
                left += width + spare
            }
            top += height + rowSpare
        }
    }

    private static func clamp(_ x: inout [Double], _ y: inout [Double], _ halfW: [Double],
                              _ above: [Double], _ below: [Double], _ size: GraphSize) {
        for i in x.indices {
            x[i] = halfW[i] * 2 >= size.width ? size.width / 2 : min(max(x[i], halfW[i]), size.width - halfW[i])
            y[i] = above[i] + below[i] >= size.height
                ? (size.height - below[i] + above[i]) / 2
                : min(max(y[i], above[i]), size.height - below[i])
        }
    }
}
