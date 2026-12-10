import CoreGraphics
import Foundation

/// Whether a live transcript follows its last words. Scrolling up stops it, so earlier lines can be
/// read; scrolling back to the bottom, or 30 seconds without a scroll, starts it again.
struct TranscriptFollow {
    static let resumeAfter: TimeInterval = 30
    /// A transcript whose end is this close below the viewport's counts as at the bottom.
    static let edge: CGFloat = 32

    private var following = true
    private var lastTop: CGFloat?
    private var lastScroll: TimeInterval = 0

    /// The transcript's top and bottom in its viewport, at `now`. Only a move of the top is a scroll:
    /// new words grow the bottom alone. Content moving down while its end is out of view is a scroll
    /// up; at the bottom it is the scroll view clamping shorter content.
    mutating func scrolled(top: CGFloat, bottom: CGFloat, viewport: CGFloat, at now: TimeInterval) {
        defer { lastTop = top }
        guard let lastTop, abs(top - lastTop) > 0.5 else { return }
        let atBottom = bottom - viewport <= Self.edge
        if top > lastTop, !atBottom {
            following = false
            lastScroll = now
        } else if !following {
            lastScroll = now
            following = atBottom
        }
    }

    /// New words arrived at `now`: whether to bring them into view.
    mutating func follows(at now: TimeInterval) -> Bool {
        if !following, now - lastScroll >= Self.resumeAfter { following = true }
        return following
    }
}
