import CoreGraphics
import Testing
@testable import MiniWhisper

@Suite struct TranscriptFollowTests {
    private static let viewport: CGFloat = 500

    /// A transcript 2000 points tall, scrolled so its bottom sits `fromBottom` below the viewport's.
    private func scroll(_ follow: inout TranscriptFollow, fromBottom: CGFloat, height: CGFloat = 2000, at now: Double) {
        let bottom = Self.viewport + fromBottom
        follow.scrolled(top: bottom - height, bottom: bottom, viewport: Self.viewport, at: now)
    }

    @Test func newWordsAtTheBottomAreFollowed() {
        var follow = TranscriptFollow()
        scroll(&follow, fromBottom: 0, at: 0)
        let followed1 = follow.follows(at: 1)
        #expect(followed1)
    }

    @Test func scrollingUpStopsFollowing() {
        var follow = TranscriptFollow()
        scroll(&follow, fromBottom: 0, at: 0)
        scroll(&follow, fromBottom: 300, at: 1)
        let followed2 = follow.follows(at: 2)
        #expect(!followed2)
    }

    @Test func growthBelowTheViewportIsNotAScroll() {
        var follow = TranscriptFollow()
        scroll(&follow, fromBottom: 0, at: 0)
        // A new paragraph: the top stays, the bottom moves down out of view.
        scroll(&follow, fromBottom: 120, height: 2120, at: 1)
        let followed1 = follow.follows(at: 1)
        #expect(followed1)
    }

    @Test func shrinkingContentClampedAtTheBottomKeepsFollowing() {
        var follow = TranscriptFollow()
        scroll(&follow, fromBottom: 0, at: 0)
        // The partial line goes; the scroll view clamps, moving the top down.
        scroll(&follow, fromBottom: 0, height: 1960, at: 1)
        let followed1 = follow.follows(at: 1)
        #expect(followed1)
    }

    @Test func scrollingBackToTheBottomFollowsAgain() {
        var follow = TranscriptFollow()
        scroll(&follow, fromBottom: 0, at: 0)
        scroll(&follow, fromBottom: 300, at: 1)
        scroll(&follow, fromBottom: 10, at: 2)
        let followed3 = follow.follows(at: 3)
        #expect(followed3)
    }

    @Test func thirtySecondsWithoutScrollingFollowsAgain() {
        var follow = TranscriptFollow()
        scroll(&follow, fromBottom: 0, at: 0)
        scroll(&follow, fromBottom: 300, at: 10)
        let followed39_9 = follow.follows(at: 39.9)
        #expect(!followed39_9)
        let followed40 = follow.follows(at: 40)
        #expect(followed40)
        // Followed once, it keeps following.
        let followed41 = follow.follows(at: 41)
        #expect(followed41)
    }

    @Test func eachScrollRestartsTheThirtySeconds() {
        var follow = TranscriptFollow()
        scroll(&follow, fromBottom: 0, at: 0)
        scroll(&follow, fromBottom: 300, at: 10)
        scroll(&follow, fromBottom: 250, at: 30)
        let followed50 = follow.follows(at: 50)
        #expect(!followed50)
        let followed60 = follow.follows(at: 60)
        #expect(followed60)
    }
}
