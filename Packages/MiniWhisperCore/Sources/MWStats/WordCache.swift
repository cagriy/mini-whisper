import Foundation
import MWSupport

/// `word-counts.json`: one `WordEntry` per kept meeting, the whole file rewritten atomically at
/// 0600 on each change. Read on first use. Nothing throws: a file that cannot be read counts as
/// empty, since the reconciler rebuilds every entry, and one that cannot be written is logged
/// while memory moves on.
public actor WordCache {
    private struct Document: Codable {
        static let schema = 1

        var schema: Int
        /// Keyed by the meeting's `uuidString`.
        var meetings: [String: WordEntry]
    }

    private struct UnknownSchema: LocalizedError {
        let schema: Int
        var errorDescription: String? { "schema \(schema)" }
    }

    private let url: URL
    private var loaded: [UUID: WordEntry]?

    public init(url: URL) {
        self.url = url
    }

    public func entries() -> [UUID: WordEntry] {
        held()
    }

    public func set(_ entry: WordEntry, for id: UUID) {
        var entries = held()
        entries[id] = entry
        save(entries)
    }

    public func remove(_ id: UUID) {
        var entries = held()
        guard entries.removeValue(forKey: id) != nil else { return }
        save(entries)
    }

    public func clear() {
        save([:])
    }

    private func held() -> [UUID: WordEntry] {
        if let loaded { return loaded }
        let entries = read()
        loaded = entries
        return entries
    }

    private func read() -> [UUID: WordEntry] {
        do {
            let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url))
            guard document.schema == Document.schema else { throw UnknownSchema(schema: document.schema) }
            return Dictionary(uniqueKeysWithValues: document.meetings.compactMap { key, entry in
                UUID(uuidString: key).map { ($0, entry) }
            })
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return [:]
        } catch {
            Log.stats.warning("\(url.lastPathComponent) not read: \(AnyError(error).description)")
            return [:]
        }
    }

    private func save(_ entries: [UUID: WordEntry]) {
        loaded = entries
        let document = Document(
            schema: Document.schema,
            meetings: Dictionary(uniqueKeysWithValues: entries.map { ($0.key.uuidString, $0.value) })
        )
        do {
            try JSONLFile.writeAtomically(document, to: url)
        } catch {
            Log.stats.warning("\(url.lastPathComponent) not written: \(AnyError(error).description)")
        }
    }
}
