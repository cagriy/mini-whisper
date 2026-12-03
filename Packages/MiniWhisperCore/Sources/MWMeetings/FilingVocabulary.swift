import Foundation

/// One tag in use and the number of meetings carrying it.
public struct TagUse: Sendable, Equatable, Hashable {
    public let tag: String
    public let count: Int

    public init(tag: String, count: Int) {
        self.tag = tag
        self.count = count
    }
}

/// The tags in use across stored meetings, read from the index (design §5 Architecture).
public enum FilingVocabulary {
    /// Tags of meetings that are not test calls, most used first, then most recently used, then by
    /// name.
    public static func tags(in entries: [IndexEntry], limit: Int) -> [TagUse] {
        var uses: [String: (count: Int, latest: Date)] = [:]
        for entry in entries where entry.test == nil {
            for tag in Set(entry.tags ?? []) {
                let use = uses[tag]
                uses[tag] = ((use?.count ?? 0) + 1, max(use?.latest ?? entry.startedAt, entry.startedAt))
            }
        }
        let ordered = uses.sorted { lhs, rhs in
            if lhs.value.count != rhs.value.count { return lhs.value.count > rhs.value.count }
            if lhs.value.latest != rhs.value.latest { return lhs.value.latest > rhs.value.latest }
            return lhs.key < rhs.key
        }
        return ordered.prefix(max(0, limit)).map { TagUse(tag: $0.key, count: $0.value.count) }
    }
}
