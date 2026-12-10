import Foundation
import Testing

@testable import MWStats

@Suite struct WordCloudTests {
    private func entry(_ words: [String: Int], topics: [String] = [], nouns: Bool = true) -> WordEntry {
        WordEntry(computed: Date(timeIntervalSince1970: 0), language: "en", nouns: nouns, words: words, topics: topics)
    }

    /// `count` terms `t000`, `t001`, …, the first the heaviest.
    private func filler(_ count: Int, from start: Int = 0) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: (start..<start + count).map { (String(format: "t%03d", $0), 1_000 - $0) })
    }

    /// Five noun entries carrying `count` filler terms between them.
    private func base(_ count: Int = 40) -> [WordEntry] {
        (0..<5).map { _ in entry(filler(count)) }
    }

    private func weights(_ cloud: WordCloud?) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: (cloud?.terms ?? []).map { ($0.term, $0.weight) })
    }

    @Test func belowFiveEntriesThereIsNoCloud() {
        #expect(WordCloud.build(entries: Array(base().prefix(4)), excluding: [], limit: 40) == nil)
        #expect(WordCloud.build(entries: base(), excluding: [], limit: 40) != nil)
    }

    @Test func belowThirtyTermsThereIsNoCloud() {
        #expect(WordCloud.build(entries: base(29), excluding: [], limit: 40) == nil)
        #expect(WordCloud.build(entries: base(30), excluding: [], limit: 40)?.terms.count == 30)
    }

    @Test func aTermWeighsItsCountsSummedAndTripledWhereItIsATopic() {
        let entries = base() + [entry(["harbor": 4], topics: ["harbor"]), entry(["harbor": 2, "quay": 1], topics: ["quay"])]

        let cloud = WordCloud.build(entries: entries, excluding: [], limit: 100)

        #expect(weights(cloud)["harbor"] == 14)
        #expect(weights(cloud)["quay"] == 3)
        #expect(weights(cloud)["t000"] == 5_000)
        let topics = Set((cloud?.terms ?? []).filter(\.isTopic).map(\.term))
        #expect(topics == ["harbor", "quay"])
    }

    @Test func fallbackTermsInHalfOrMoreOfThoseEntriesAreDropped() {
        let plain = [
            entry(["the": 50, "harbor": 3], nouns: false),
            entry(["the": 40, "harbor": 2], nouns: false),
            entry(["the": 30, "lantern": 1], nouns: false),
            entry(["and": 30, "lantern": 1], nouns: false),
            entry(["and": 30], nouns: false),
            entry(["and": 30], nouns: false),
        ]

        let cloud = WordCloud.build(entries: base() + plain, excluding: [], limit: 100)

        #expect(weights(cloud)["the"] == nil)
        #expect(weights(cloud)["and"] == nil)
        #expect(weights(cloud)["harbor"] == 5)
        #expect(weights(cloud)["lantern"] == 2)
    }

    @Test func fallbackEntriesAreIgnoredWhileFewerThanFive() {
        let plain = (0..<4).map { _ in entry(["lantern": 100], nouns: false) }

        let few = WordCloud.build(entries: base() + plain, excluding: [], limit: 100)
        // Five more keep `lantern` under half of the fallback entries.
        let others = (0..<5).map { entry(["harbor\($0)": 1], nouns: false) }
        let enough = WordCloud.build(entries: base() + plain + others, excluding: [], limit: 100)

        #expect(weights(few)["lantern"] == nil)
        #expect(weights(enough)["lantern"] == 400)
    }

    @Test func termsMatchingAWordOfANameAreLeftOut() {
        let entries = base() + [entry(["zoe": 9, "quellmark": 9, "harbor": 9, "tobin": 9])]

        let cloud = WordCloud.build(entries: entries, excluding: ["Zoë Quellmark", "TOBIN"], limit: 100)

        #expect(weights(cloud)["zoe"] == nil)
        #expect(weights(cloud)["quellmark"] == nil)
        #expect(weights(cloud)["tobin"] == nil)
        #expect(weights(cloud)["harbor"] == 9)
    }

    @Test func theLimitShowsTheTopTermsByWeightTiesAlphabetically() {
        var heavy = filler(120)
        heavy["zebra"] = 1_000 - 19  // ties with t019
        let entries = (0..<5).map { _ in entry(heavy) }

        let twenty = WordCloud.build(entries: entries, excluding: [], limit: 20)
        let hundred = WordCloud.build(entries: entries, excluding: [], limit: 100)

        #expect(Set(weights(twenty).keys) == Set(filler(20).keys))
        #expect(weights(hundred).count == 100)
        #expect(weights(hundred)["zebra"] != nil)
        #expect(weights(hundred)["t099"] == nil)
    }

    @Test func fewerTermsThanTheLimitShowsEveryTerm() {
        #expect(WordCloud.build(entries: base(45), excluding: [], limit: 100)?.terms.count == 45)
    }

    @Test func shownTermsAreBandedByRankTenTwentyThirtyAndTheRest() {
        func bands(_ limit: Int) -> [WordCloud.Band: Int] {
            let cloud = WordCloud.build(entries: base(120), excluding: [], limit: limit)
            return Dictionary(grouping: cloud?.terms ?? [], by: \.band).mapValues(\.count)
        }

        #expect(bands(40) == [.top: 4, .second: 8, .third: 12, .rest: 16])
        #expect(bands(20) == [.top: 2, .second: 4, .third: 6, .rest: 8])
        #expect(bands(100) == [.top: 10, .second: 20, .third: 30, .rest: 40])

        let cloud = WordCloud.build(entries: base(40), excluding: [], limit: 40)
        let byRank = (cloud?.terms ?? []).sorted { $0.rank < $1.rank }
        #expect(byRank.map(\.term) == filler(40).keys.sorted())
        #expect(byRank.prefix(4).allSatisfy { $0.band == .top })
        #expect(byRank.suffix(16).allSatisfy { $0.band == .rest })
    }

    @Test func fnv1a64MatchesTheReferenceValues() {
        #expect(WordCloud.fnv1a64("") == 0xcbf2_9ce4_8422_2325)
        #expect(WordCloud.fnv1a64("a") == 0xaf63_dc4c_8601_ec8c)
        #expect(WordCloud.fnv1a64("foobar") == 0x8594_4171_f739_67e8)
    }

    @Test func termsAreOrderedByTheirFNVHashTheSameOnEveryBuild() throws {
        let cloud = try #require(WordCloud.build(entries: base(), excluding: [], limit: 40))

        let hashes = cloud.terms.map { WordCloud.fnv1a64($0.term) }
        #expect(hashes == hashes.sorted())
        #expect(cloud.terms.map(\.term) != filler(40).keys.sorted())
        #expect(WordCloud.build(entries: Array(base().reversed()), excluding: [], limit: 40) == cloud)
    }
}
