import Foundation
import Testing

import MWMeetings
@testable import MWStats
import MWTestSupport

@Suite struct WordTallyTests {
    private let computed = Date(timeIntervalSince1970: 1_796_378_531)  // 2026-12-04T10:02:11Z
    private let fallback: WordTally.NounSupport = { _ in false }

    private func tally(_ transcript: String, summary: String? = nil, nounSupport: WordTally.NounSupport? = nil) -> WordEntry {
        WordTally.entry(transcript: transcript, summary: summary, computed: computed, nounSupport: nounSupport ?? WordTally.nounSupport)
    }

    @Test func englishNounsAreKeptAndPersonalNamesDropped() {
        let entry = tally("""
            Marla Penwick repaired the bridges near the river. Then Marla Penwick painted the fences in \
            the garden. The engineers ordered new bridges and the garden needs more fences.
            """)

        #expect(entry.language == "en")
        #expect(entry.nouns)
        #expect(entry.words["bridge"] == 2)
        #expect(entry.words["fence"] == 2)
        #expect(entry.words["garden"] == 2)
        #expect(entry.words["river"] == 1)
        #expect(entry.words["engineer"] == 1)
        for dropped in ["marla", "penwick", "repair", "repaired", "the", "near", "new"] {
            #expect(entry.words[dropped] == nil, "\(dropped)")
        }
        #expect(entry.computed == computed)
    }

    @Test func termsAreLowerCasedLemmas() {
        let entry = tally("Ladders need paint. The bridges and the ladders are old.")

        #expect(entry.words["ladder"] == 2)
        #expect(entry.words["bridge"] == 1)
        #expect(entry.words.keys.allSatisfy { $0 == $0.lowercased() })
    }

    @Test func withoutNounSupportEveryWordOfThreeLettersOrMoreThatIsNoNumberCounts() {
        let entry = tally("The 42 big Cats ran 3.5 km to the den on 2026 roads.", nounSupport: fallback)

        #expect(!entry.nouns)
        #expect(entry.language == "en")
        #expect(entry.words == ["the": 2, "big": 1, "cats": 1, "ran": 1, "den": 1, "roads": 1])
    }

    @Test func anUndeterminedLanguageTakesTheFallback() {
        let entry = tally("")

        #expect(entry.language == "und")
        #expect(!entry.nouns)
        #expect(entry.words.isEmpty)
        #expect(entry.topics.isEmpty)
    }

    @Test func nounEntriesKeepTheTwoHundredMostFrequentTermsTiesAlphabetically() {
        // Shaped like nouns, which the English tagger reads as such in this frame.
        let stems = ["bl", "kr", "sp", "tr", "gl", "pr", "fl", "dr", "st", "cl", "br", "sn", "pl", "gr", "sk"]
        var terms: [String] = []
        for suffix in ["vment", "vness", "vtion"] {
            for stem in stems {
                for vowel in ["a", "e", "i", "o", "u"] { terms.append(stem + vowel + suffix) }
            }
        }
        let twice = Set(terms.prefix(150))
        let sentences: [String] = terms.flatMap { term -> [String] in
            let sentence = "The \(term) is broken."
            return twice.contains(term) ? [sentence, sentence] : [sentence]
        }
        let text = sentences.joined(separator: " ")

        let entry = tally(text)

        #expect(entry.nouns)
        #expect(entry.words.count == WordTally.nounLimit)
        #expect(WordTally.nounLimit == 200)
        let kept = Set(entry.words.keys)
        #expect(twice.isSubset(of: kept))
        let singles = terms.filter { !twice.contains($0) }.sorted()
        #expect(kept == twice.union(singles.prefix(50)))
    }

    @Test func fallbackEntriesKeepTheSixHundredMostFrequentTermsTiesAlphabetically() {
        let letters = Array("abcdefghij")
        let terms = letters.flatMap { a in letters.flatMap { b in letters.map { c in "zq\(a)\(b)\(c)" } } }.prefix(700)
        let heavy = Array(terms.suffix(10))
        let text = (terms + heavy).joined(separator: " ")

        let entry = tally(text, nounSupport: fallback)

        #expect(WordTally.fallbackLimit == 600)
        #expect(entry.words.count == 600)
        for term in heavy { #expect(entry.words[term] == 2) }
        #expect(Set(entry.words.keys) == Set(heavy).union(terms.sorted().prefix(590)))
    }

    @Test func topicsAreTheSummaryHeadingsThroughTheSameFilter() {
        let summary = """
            ## Budget for the garden

            - The council agreed.

            ## Ladders and Zorvik Quellmark

            ## Next Steps

            - Order the bridges.
            """
        let transcript = "The council discussed the budget for the garden and the ladders."

        let nouns = tally(transcript, summary: summary)
        let plain = tally(transcript, summary: summary, nounSupport: fallback)

        #expect(nouns.topics.contains("budget"))
        #expect(nouns.topics.contains("garden"))
        #expect(nouns.topics.contains("ladder"))
        for dropped in ["for", "the", "and", "next", "steps", "bridge"] {
            #expect(!nouns.topics.contains(dropped), "\(dropped)")
        }
        #expect(plain.topics == ["and", "budget", "for", "garden", "ladders", "quellmark", "the", "zorvik"])
    }

    @Test func aFourSectionSummaryGivesNoTopics() {
        let summary = """
            ## Summary

            The council discussed the budget.

            ## Action Items

            - Order the ladders.
            """

        #expect(tally("The council discussed the budget.", summary: summary).topics.isEmpty)
        #expect(tally("The council discussed the budget.", summary: summary, nounSupport: fallback).topics.isEmpty)
    }

    @Test func aMeetingIsTalliedFromItsSegmentsAndSummary() {
        let meeting = MeetingFixtures.make(
            segments: [
                Segment(speaker: 0, start: 0, end: 4, text: "The ladders arrived.", session: 0),
                Segment(speaker: 0, start: 4, end: 9, text: "The ladders and the lanterns are stored.", session: 0),
            ],
            summary: Summary(
                text: "## Lanterns\n\n- Stored.", model: "m", createdAt: computed,
                inputTokens: 0, outputTokens: 0, costUSD: 0
            )
        )

        let entry = WordTally.entry(for: meeting, computed: computed, nounSupport: fallback)

        #expect(entry.words == ["the": 3, "ladders": 2, "arrived": 1, "and": 1, "lanterns": 1, "are": 1, "stored": 1])
        #expect(entry.topics == ["lanterns"])
    }

    @Test func anEntryEncodesInTheWordCountsShape() throws {
        let entry = WordEntry(computed: computed, language: "en", nouns: true, words: ["budget": 12, "release": 9], topics: ["budget"])

        let data = try JSONEncoder().encode(entry)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(object.keys) == ["computed", "language", "nouns", "words", "topics"])
        let stamp = try #require(object["computed"] as? String)
        #expect(stamp.hasPrefix("2026-12-04T10:02:11"))
        #expect(try JSONDecoder().decode(WordEntry.self, from: data) == entry)
        let written = Data(#"{"computed":"2026-11-30T10:02:11Z","language":"en","nouns":false,"words":{"oak":2},"topics":[]}"#.utf8)
        let read = try JSONDecoder().decode(WordEntry.self, from: written)
        #expect(read.computed == Date(timeIntervalSince1970: 1_796_032_931))
        #expect(read.words == ["oak": 2])
    }
}
