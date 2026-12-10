import Foundation
import MWConfig
import MWMeetings
import MWSupport
import MWUsage
import Observation

/// What the Meetings page needs of the store; `MeetingStore` conforms. The list renames and
/// deletes through it directly (*Planning decisions taken* #22).
protocol MeetingLibrary: MeetingReading {
    var isIndexMissing: Bool { get }
    func refreshIndex() async throws -> [IndexEntry]
    func delete(_ id: UUID) async throws
    func deleteAudio(_ id: UUID) async throws
    func retitle(_ id: UUID, to title: String) async throws
}

extension MeetingStore: MeetingLibrary {}

/// Everything the Meetings page decides (design v6 §3 R18, §5.9; mockup
/// `mockup-v6-overview.html`): day groups, row and count texts, and the open, export, delete
/// and rename intents.
@MainActor
@Observable
final class MeetingsListModel {
    struct Dependencies {
        var library: any MeetingLibrary
        var now: @Sendable () -> Date
        /// Its time zone sets the day groups and start times.
        var calendar: Calendar
        /// The meeting hotkey as shown, for the empty state.
        var hotkey: @MainActor () -> String
        /// A meeting held by a session: its own controller renames it, and it cannot be deleted.
        var isOpen: @MainActor (UUID) -> Bool
        /// Renames an open meeting through its window; false when it is not open.
        var retitleOpen: @MainActor (UUID, String) async -> Bool
        var open: @MainActor (UUID) async throws -> Void
        var export: @MainActor (MeetingExporter.Kind, UUID) -> Void
        var startMeeting: @MainActor () -> Void
        var showInFinder: @MainActor () -> Void
        /// After a whole meeting is deleted, with its id: its word counts go with it (design v14 R20).
        var deleted: @MainActor (UUID) async -> Void
        /// The configured project names.
        var projects: @MainActor () -> [String] = { [] }
    }

    /// Design v13 R12: one project (or No project) and one tag, combined with AND. Not kept across
    /// launches.
    struct Filter: Equatable {
        enum Project: Equatable {
            case all
            /// Meetings without a project, test calls left out.
            case none
            case named(String)
        }

        var project = Project.all
        var tag: String?

        var isActive: Bool { project != .all || tag != nil }
    }

    /// One entry of a filter menu.
    struct FilterChoice<Value: Equatable>: Equatable {
        let value: Value
        let title: String
        var checked = false
        var separated = false
    }

    /// A filter nothing matches.
    struct NoMatches: Equatable {
        let title: String
        let detail: String?
    }

    struct Row: Identifiable, Equatable {
        let id: UUID
        let title: String
        let mode: MeetingMode
        /// R18: the summary's topics or first sentence; without a summary, the first transcript
        /// line in curly quotes.
        let subLine: String
        /// The sub line quotes the transcript, and is shown in italics.
        let subLineIsTranscript: Bool
        let meta: String
        /// The start, "14:30".
        let time: String
        let audioBytes: Int
        /// A test call: the TEST chip follows the title (R23).
        let isTest: Bool
        /// Leads the meta line (design v13 R12).
        var project: String?
    }

    struct DayGroup: Identifiable, Equatable {
        let id: Date
        let title: String
        let rows: [Row]
    }

    /// One entry of a row's Export ▾ menu.
    struct ExportItem: Equatable {
        enum Action: Equatable {
            case export(MeetingExporter.Kind)
            case deleteAudio
        }

        let title: String
        let action: Action
    }

    /// A delete waiting for its confirmation.
    struct Deletion: Equatable {
        let id: UUID
        let audioOnly: Bool
        let prompt: String
        let detail: String
        let confirmTitle: String
    }

    private let deps: Dependencies
    @ObservationIgnored private let timeFormat: DateFormatter
    @ObservationIgnored private let dayFormat: DateFormatter
    /// Newest first.
    private(set) var entries: [IndexEntry] = []
    private(set) var pendingDeletion: Deletion?
    private(set) var errorMessage: String?
    var filter = Filter()

    init(deps: Dependencies) {
        self.deps = deps
        timeFormat = Self.formatter("HH:mm", deps.calendar)
        dayFormat = Self.formatter("EEEE d MMM", deps.calendar)
    }

    // MARK: - Outputs

    var days: [DayGroup] {
        var groups: [(day: Date, rows: [Row])] = []
        for entry in visibleEntries {
            let day = deps.calendar.startOfDay(for: entry.startedAt)
            if groups.last?.day == day {
                groups[groups.count - 1].rows.append(row(for: entry))
            } else {
                groups.append((day, [row(for: entry)]))
            }
        }
        return groups.map { DayGroup(id: $0.day, title: dayTitle($0.day), rows: $0.rows) }
    }

    /// "12 meetings · 310 MB audio", under the page title; "2 of 12 meetings" while filtered.
    var footer: String {
        if filter.isActive { return "\(visibleEntries.count) of \(Self.plural(entries.count, "meeting"))" }
        let audio = entries.reduce(0) { $0 + $1.audioBytes }
        let count = Self.plural(entries.count, "meeting")
        return audio > 0 ? "\(count) · \(Self.size(audio)) audio" : count
    }

    var projectMenuTitle: String {
        switch filter.project {
        case .all: "Project: All"
        case .none: "Project: No project"
        case .named(let name): "Project: \(name)"
        }
    }

    var tagMenuTitle: String { "Tag: \(filter.tag ?? "All")" }

    /// All, the configured and the indexed project names sorted ignoring case, then No project.
    var projectChoices: [FilterChoice<Filter.Project>] {
        let named = projectNames.map { FilterChoice(value: Filter.Project.named($0), title: $0) }
        return ([FilterChoice(value: .all, title: "All")] + named + [
            FilterChoice(value: .none, title: "No project", separated: true),
        ]).map { choice in
            var choice = choice
            choice.checked = choice.value == filter.project
            return choice
        }
    }

    /// All, then the 40 most used tags alphabetically, and the set tag when it is not among them.
    var tagChoices: [FilterChoice<String?>] {
        var tags = FilingVocabulary.tags(in: entries, limit: Self.tagMenuLimit).map(\.tag)
        if let set = filter.tag, !tags.contains(set) { tags.append(set) }
        tags.sort { $0.caseInsensitiveCompare($1) == .orderedAscending }
        return [FilterChoice(value: nil, title: "All", checked: filter.tag == nil)]
            + tags.map { FilterChoice(value: $0, title: $0, checked: $0 == filter.tag) }
    }

    /// A filter nothing matches, naming it.
    var noMatches: NoMatches? {
        guard filter.isActive, !entries.isEmpty, visibleEntries.isEmpty else { return nil }
        let detail: String? = switch (filter.project, filter.tag) {
        case (.named(let name), let tag?): "Nothing is filed under \(name) with the tag \(tag)."
        case (.named(let name), nil): "Nothing is filed under \(name)."
        case (.none, let tag?): "No meetings without a project have the tag \(tag)."
        case (.all, let tag?): "No meetings have the tag \(tag)."
        // Every meeting is filed: the design names no sentence for it.
        case (.none, nil), (.all, nil): nil
        }
        return NoMatches(title: "No meetings match", detail: detail)
    }

    func resetFilter() {
        filter = Filter()
    }

    /// R16: before the first meeting, the message naming the hotkey.
    var emptyState: String? {
        guard entries.isEmpty else { return nil }
        return "Press \(deps.hotkey()) or choose Start Meeting… from the menu bar. Mini Whisper transcribes live with"
            + " speaker labels, keeps your notes beside the transcript and writes a summary when you stop."
    }

    func canDelete(_ row: Row) -> Bool {
        !deps.isOpen(row.id)
    }

    /// Why Delete is disabled (R12), or nil when it is not.
    func deleteHelp(_ row: Row) -> String? {
        canDelete(row) ? nil : "This meeting is recording, on screen, or its summary is being written"
    }

    func exportItems(for row: Row) -> [ExportItem] {
        var items = [
            ExportItem(title: "Export transcript…", action: .export(.transcript)),
            ExportItem(title: "Export summary…", action: .export(.summary)),
            ExportItem(title: "Export both…", action: .export(.both)),
        ]
        if row.audioBytes > 0 {
            items.append(ExportItem(title: "Delete audio (\(Self.size(row.audioBytes)))", action: .deleteAudio))
        }
        return items
    }

    // MARK: - Intents

    /// §5.7 Missing `index.json`: rebuilt by folder scan on the first list.
    func reload() async {
        do {
            let library = deps.library
            let listed = library.isIndexMissing ? try await library.refreshIndex() : try library.index()
            entries = listed.sorted { $0.startedAt > $1.startedAt }
            keepExistingFilter()
            errorMessage = nil
        } catch {
            show(error, doing: "list")
        }
    }

    func open(_ row: Row) async {
        do {
            try await deps.open(row.id)
        } catch {
            show(error, doing: "open")
        }
    }

    func perform(_ item: ExportItem, on row: Row) {
        switch item.action {
        case .export(let kind): deps.export(kind, row.id)
        case .deleteAudio: requestDelete(row, audioOnly: true)
        }
    }

    func requestDelete(_ row: Row, audioOnly: Bool = false) {
        guard canDelete(row) else { return }
        pendingDeletion = audioOnly
            ? Deletion(
                id: row.id, audioOnly: true, prompt: "Delete the audio of “\(row.title)”?",
                detail: "The transcript, notes and summary stay.", confirmTitle: "Delete Audio"
            )
            : Deletion(
                id: row.id, audioOnly: false, prompt: "Delete “\(row.title)”?",
                detail: "Its transcript, notes, summary and audio are removed. This cannot be undone.",
                confirmTitle: "Delete"
            )
    }

    func cancelDeletion() {
        pendingDeletion = nil
    }

    func confirmDeletion() async {
        guard let deletion = pendingDeletion else { return }
        pendingDeletion = nil
        var failure: (any Error)?
        do {
            if deletion.audioOnly {
                try await deps.library.deleteAudio(deletion.id)
            } else {
                try await deps.library.delete(deletion.id)
                await deps.deleted(deletion.id)
            }
        } catch {
            failure = error
        }
        await reload()
        // After the reload, which clears the message when the list reads.
        if let failure { show(failure, doing: "delete") }
    }

    /// R15: an open meeting renames through its window, so its next save keeps the title.
    func rename(_ row: Row, to title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != row.title else { return }
        var failure: (any Error)?
        if await !deps.retitleOpen(row.id, title) {
            do {
                try await deps.library.retitle(row.id, to: title)
            } catch {
                failure = error
            }
        }
        await reload()
        if let failure { show(failure, doing: "rename") }
    }

    func startMeeting() { deps.startMeeting() }

    func showInFinder() { deps.showInFinder() }

    // MARK: - Filtering

    private static let tagMenuLimit = 40

    private var visibleEntries: [IndexEntry] {
        guard filter.isActive else { return entries }
        return entries.filter { entry in
            let project = switch filter.project {
            case .all: true
            case .none: entry.project == nil && entry.test == nil
            case .named(let name): entry.project.map { ProjectName.same($0, name) } ?? false
            }
            return project && (filter.tag.map { entry.tags?.contains($0) ?? false } ?? true)
        }
    }

    /// The configured names, then those only the index holds, one per name ignoring case.
    private var projectNames: [String] {
        var names: [String] = []
        for name in deps.projects() + entries.compactMap(\.project)
        where !names.contains(where: { ProjectName.same($0, name) }) {
            names.append(name)
        }
        return names.sorted { $0.caseInsensitiveCompare($1) == .orderedAscending }
    }

    /// A renamed or deleted project, or a tag no meeting carries any longer, falls back to All; a
    /// project still there takes its current spelling.
    private func keepExistingFilter() {
        if case .named(let name) = filter.project {
            filter.project = projectNames.first { ProjectName.same($0, name) }.map { .named($0) } ?? .all
        }
        if let tag = filter.tag, !entries.contains(where: { $0.tags?.contains(tag) ?? false }) {
            filter.tag = nil
        }
    }

    // MARK: - Presentation

    private func row(for entry: IndexEntry) -> Row {
        let quoted = !entry.hasSummary && !entry.excerpt.isEmpty
        return Row(
            id: entry.id,
            title: entry.title,
            mode: entry.mode,
            subLine: quoted ? "\u{201C}\(entry.excerpt)\u{201D}" : entry.excerpt,
            subLineIsTranscript: !entry.hasSummary,
            meta: meta(of: entry),
            time: timeFormat.string(from: entry.startedAt),
            audioBytes: entry.audioBytes,
            isTest: entry.test != nil,
            project: entry.project
        )
    }

    /// "48 min · Remote call · 3 speakers · $0.40"; a test call reads
    /// "2 min · WER 6.4% · AssemblyAI Universal-Streaming · $0.02", without the WER until it is scored.
    private func meta(of entry: IndexEntry) -> String {
        var parts = [Self.duration(entry.duration)]
        if let test = entry.test {
            if let wer = test.wer { parts.append(String(format: "WER %.1f%%", wer * 100)) }
            parts += [entry.engine.title, Pricing.dollars(entry.costUSD)]
            return parts.joined(separator: " · ")
        }
        parts += [
            MeetingWindowModel.title(of: entry.mode),
            Self.plural(entry.speakerCount, "speaker"),
            Pricing.dollars(entry.costUSD),
        ]
        if !entry.hasSummary { parts.append("No summary") }
        return parts.joined(separator: " · ")
    }

    private func dayTitle(_ day: Date) -> String {
        Self.dayTitle(day, now: deps.now(), calendar: deps.calendar, format: dayFormat)
    }

    /// "Today", "Yesterday", or the day as `format` writes it.
    static func dayTitle(_ day: Date, now: Date, calendar: Calendar, format: DateFormatter) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return format.string(from: day)
    }

    static func formatter(_ pattern: String, _ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter
    }

    /// "48 min", "1 h 12 min", "2 h 04 min".
    static func duration(_ seconds: Double) -> String {
        let minutes = Int(max(0, seconds)) / 60
        guard minutes >= 60 else { return "\(minutes) min" }
        return String(format: "%d h %02d min", minutes / 60, minutes % 60)
    }

    /// Decimal megabytes, as Finder shows them.
    private static func size(_ bytes: Int) -> String {
        bytes >= 1_000_000_000
            ? String(format: "%.1f GB", Double(bytes) / 1e9)
            : "\(max(1, Int((Double(bytes) / 1e6).rounded()))) MB"
    }

    private static func plural(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    private func show(_ error: any Error, doing action: String) {
        let reason = AnyError(error).description
        Log.meeting.warning("meetings list: \(action) failed: \(reason)")
        errorMessage = reason
    }
}
