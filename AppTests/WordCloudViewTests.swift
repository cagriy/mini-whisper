import Foundation
import MWStats
import SwiftUI
import Testing
@testable import MiniWhisper

/// The word cloud's sizes, colours and reading order (design §5 Interfaces › Graph page › Words; R18,
/// R37), and the Words panel's stepper label.
@Suite struct WordCloudViewTests {
    /// 40 terms, `term00` heaviest; `term03` is a summary-heading word.
    private static func cloud() throws -> WordCloud {
        let words = Dictionary(uniqueKeysWithValues: (0..<40).map { (String(format: "term%02d", $0), 100 - $0) })
        let entries = (0..<5).map { index in
            WordEntry(
                computed: Date(timeIntervalSince1970: 0), language: "en", nouns: true, words: words,
                topics: index == 0 ? ["term03"] : []
            )
        }
        return try #require(WordCloud.build(entries: entries, excluding: [], limit: 40))
    }

    @Test func eachBandHasItsTypeStyle() {
        #expect(WordCloudView.style(.top) == DS.TextStyle.display)
        #expect(WordCloudView.style(.second) == DS.TextStyle.title)
        #expect(WordCloudView.style(.third) == DS.TextStyle.titleDialog)
        #expect(WordCloudView.style(.rest) == DS.TextStyle.cloudSmall)
    }

    @Test func headingWordsAreInTheAccentAndTheLargestInText() throws {
        let terms = Dictionary(uniqueKeysWithValues: try Self.cloud().terms.map { ($0.term, $0) })
        let topic = try #require(terms["term03"])
        #expect(topic.isTopic)
        #expect(WordCloudView.colour(topic) == DS.Colors.accent)
        let top = try #require(terms["term00"]), second = try #require(terms["term05"])
        #expect(top.band == .top && second.band == .second)
        #expect(WordCloudView.colour(top) == DS.Colors.text)
        #expect(WordCloudView.colour(second) == DS.Colors.text)
        let third = try #require(terms["term20"]), rest = try #require(terms["term39"])
        #expect(third.band == .third && rest.band == .rest)
        #expect(WordCloudView.colour(third) == DS.Colors.textSecondary)
        #expect(WordCloudView.colour(rest) == DS.Colors.textSecondary)
    }

    @Test func wordsAreReadHeaviestFirst() throws {
        let terms = try Self.cloud().terms
        let spoken = terms.sorted { WordCloudView.priority($0) > WordCloudView.priority($1) }.map(\.rank)
        #expect(spoken == Array(0..<40))
        #expect(terms.map(\.rank) != Array(0..<40), "drawn in hash order, not by weight")
    }

    @Test func theStepperReadsTheNumberOfWords() {
        #expect(WordsPanel.label(40) == "40 words")
        #expect(WordsPanel.label(100) == "100 words")
    }
}
