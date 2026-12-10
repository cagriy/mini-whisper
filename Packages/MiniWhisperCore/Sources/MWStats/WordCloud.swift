import Foundation

/// The cloud of the heaviest terms across word-count entries.
public struct WordCloud: Sendable, Equatable {
    /// Size by rank: the top 10% of the shown terms, the next 20%, the next 30%, the rest.
    public enum Band: Sendable, Hashable { case top, second, third, rest }

    public struct Term: Sendable, Equatable {
        public let term: String
        public let weight: Int
        /// 0 for the heaviest; the reading order.
        public let rank: Int
        public let band: Band
        /// One of a counted entry's summary-heading terms.
        public let isTopic: Bool
    }

    /// In FNV-1a order, the same on every launch.
    public let terms: [Term]

    static let minimumEntries = 5
    static let minimumTerms = 30

    /// Nil below `minimumEntries` entries or `minimumTerms` terms. `names` are left out word by
    /// word, case and diacritics folded.
    public static func build(entries: [WordEntry], excluding names: [String], limit: Int) -> WordCloud? {
        guard entries.count >= minimumEntries else { return nil }

        let plain = entries.filter { !$0.nouns }
        let usesPlain = plain.count >= minimumEntries
        // Terms in half or more of the fallback entries are the language's common words.
        let common: Set<String> = usesPlain
            ? Set(
                plain.flatMap(\.words.keys)
                    .reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
                    .filter { $0.value * 2 >= plain.count }.keys
            )
            : []
        let left = Set(names.flatMap { name in
            fold(name).split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
        })

        var weights: [String: Int] = [:]
        var topics: Set<String> = []
        for entry in entries where entry.nouns || usesPlain {
            let entryTopics = Set(entry.topics)
            for (term, count) in entry.words where count > 0 {
                if !entry.nouns && common.contains(term) { continue }
                let topic = entryTopics.contains(term)
                weights[term, default: 0] += topic ? 3 * count : count
                if topic { topics.insert(term) }
            }
        }
        // After summing, so each distinct term is folded once.
        weights = weights.filter { !left.contains(fold($0.key)) }
        guard weights.count >= minimumTerms else { return nil }

        let shown = weights.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(max(0, limit))
        let cuts = [0.1, 0.3, 0.6].map { Int((Double(shown.count) * $0).rounded()) }
        let terms = shown.enumerated().map { rank, pair in
            Term(term: pair.key, weight: pair.value, rank: rank, band: band(rank, cuts), isTopic: topics.contains(pair.key))
        }
        return WordCloud(terms: terms.sorted { (fnv1a64($0.term), $0.term) < (fnv1a64($1.term), $1.term) })
    }

    private static func band(_ rank: Int, _ cuts: [Int]) -> Band {
        if rank < max(1, cuts[0]) { return .top }
        if rank < cuts[1] { return .second }
        if rank < cuts[2] { return .third }
        return .rest
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// 64-bit FNV-1a of the UTF-8 bytes: `hashValue` is seeded per process.
    static func fnv1a64(_ text: String) -> UInt64 {
        text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }
    }
}
