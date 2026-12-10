import Foundation

/// The Graph page's motion (design §5 Control flow › Motion): the opening, a change of view, the switch
/// between 2D and 3D, the focus list's fade and the 3D graph's one turn. With Reduce Motion every
/// duration is 0 and the graph never turns on its own.
enum GraphMotion {
    /// Each figure's own fade and glide on opening, ease-out cubic.
    static let openingFigure: TimeInterval = 0.52
    /// Between figures on opening, by rank.
    static let openingStagger: TimeInterval = 0.018
    /// The opening's links finish fading in at this time.
    static let openingLength: TimeInterval = 0.9
    /// A figure starts its opening glide this share of the way from the centre to its place.
    static let openingFrom = 0.3
    /// The links fade in over this last share of `openingLength`.
    static let openingLinks = 0.55
    /// A re-centre, kinds or range change, ease-out quartic.
    static let change: TimeInterval = 0.5
    /// 2D ↔ 3D: depth, turn and tilt together, ease-out quartic.
    static let dimensions: TimeInterval = 0.7
    /// The focus list's fade, ease-out.
    static let focusList: TimeInterval = 0.3
    /// One full turn of the 3D graph, counting only the time it is not paused.
    static let turn: TimeInterval = 50

    static func easeOutCubic(_ t: Double) -> Double {
        let u = 1 - t
        return 1 - u * u * u
    }

    /// Quick to leave, slow to settle.
    static func easeOutQuartic(_ t: Double) -> Double {
        let u = 1 - t
        return 1 - u * u * u * u
    }
}
