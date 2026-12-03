import MWConfig
import MWMeetings
import MWSupport
import Observation

/// Settings › Meetings' Projects card (design §5 UI: Settings › Meetings, R10, R11). Adding, a
/// hint and the default write `config.json` directly; a rename or delete goes through the
/// refiler, which reaches the meetings first.
@MainActor
@Observable
final class ProjectsModel {
    struct Dependencies {
        var refiler = ProjectRefiler()
        /// Stored meetings filed under the project, for the delete dialog.
        var meetingCount: @MainActor (_ project: String) async -> Int = { _ in 0 }
    }

    struct Row: Equatable, Identifiable {
        let name: String
        let hint: String?
        let isDefault: Bool

        var id: String { name }
        var hintText: String { hint ?? "No hint" }
    }

    struct DeletePrompt: Equatable {
        let name: String
        let title: String
        let message: String
    }

    static let fullText = "Up to \(Config.maximumProjects) projects."
    static let duplicateText = "A project with this name exists"

    /// Sorted ignoring case.
    private(set) var rows: [Row] = []
    /// The add row's and the edited row's duplicate error.
    private(set) var addError: String?
    private(set) var editError: String?
    /// A rename, delete or write that did not complete.
    private(set) var failure: String?
    private(set) var pendingDelete: DeletePrompt?
    /// A rename or delete is under way: the rows' controls are disabled.
    private(set) var isBusy = false

    @ObservationIgnored private let store: ConfigStore
    @ObservationIgnored private let deps: Dependencies

    init(config: Config, store: ConfigStore, deps: Dependencies) {
        self.store = store
        self.deps = deps
        refresh(from: config)
    }

    var canAdd: Bool { rows.count < Config.maximumProjects }

    /// The list as another writer left it, adopted without a write of our own.
    func refresh(from config: Config) {
        rows = config.meetingProjects.map { project in
            Row(
                name: project.name, hint: project.hint.isEmpty ? nil : project.hint,
                isDefault: config.meetingDefaultProject.map { ProjectName.same($0, project.name) } ?? false
            )
        }
        .sorted { $0.name.caseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// False when nothing was added: a blank name, a name in use, a full list or a failed write.
    func add(name: String, hint: String) async -> Bool {
        addError = nil
        guard !isBusy, canAdd, let name = ProjectName.sanitised(name) else { return false }
        guard !rows.contains(where: { ProjectName.same($0.name, name) }) else {
            addError = Self.duplicateText
            return false
        }
        return await write { $0.addProject(name: name, hint: hint) }
    }

    /// The edit row's Save: a new name renames the project across its meetings first (R11); a
    /// hint alone is only written. False keeps the row editing.
    func save(_ old: String, name: String, hint: String) async -> Bool {
        editError = nil
        guard !isBusy, let name = ProjectName.sanitised(name) else { return false }
        if name != old {
            guard !rows.contains(where: { !ProjectName.same($0.name, old) && ProjectName.same($0.name, name) }) else {
                editError = Self.duplicateText
                return false
            }
            guard await sweep({ try await self.deps.refiler.rename(old, to: name) }) else { return false }
        }
        let current = rows.first { ProjectName.same($0.name, name) }?.hint ?? ""
        guard hint.trimmingCharacters(in: .whitespacesAndNewlines) != current else { return true }
        return await write { $0.setProjectHint(name, hint: hint) }
    }

    /// Nil clears the default.
    func setDefault(_ name: String?) async {
        guard !isBusy else { return }
        _ = await write { $0.setDefaultProject(name) }
    }

    /// Delete asks first, naming how many meetings lose the project.
    func requestDelete(_ name: String) async {
        guard !isBusy else { return }
        let count = await deps.meetingCount(name)
        let message = switch count {
        case 0: "No meetings are filed under it."
        case 1: "1 meeting becomes unassigned. Its tags stay."
        default: "\(count) meetings become unassigned. Their tags stay."
        }
        pendingDelete = DeletePrompt(name: name, title: "Delete “\(name)”?", message: message)
    }

    func confirmDelete() async {
        guard let prompt = pendingDelete else { return }
        pendingDelete = nil
        _ = await sweep { try await self.deps.refiler.delete(prompt.name) }
    }

    func cancelDelete() {
        pendingDelete = nil
    }

    /// The edit row was cancelled or the add row cleared.
    func clearErrors() {
        addError = nil
        editError = nil
    }

    private func sweep(_ run: @MainActor () async throws -> Void) async -> Bool {
        isBusy = true
        failure = nil
        defer { isBusy = false }
        do {
            try await run()
        } catch let error as RefileError {
            Log.config.error("projects: \(error.failed) meetings not refiled")
            failure = "Couldn't update \(error.failed == 1 ? "1 meeting" : "\(error.failed) meetings"). Try again."
            return false
        } catch {
            return failed(error)
        }
        refresh(from: await store.load())
        return true
    }

    private func write(_ change: @escaping @Sendable (inout Config) -> Void) async -> Bool {
        failure = nil
        do {
            try await store.update(change)
        } catch {
            return failed(error)
        }
        refresh(from: await store.load())
        return true
    }

    private func failed(_ error: any Error) -> Bool {
        let reason = AnyError(error).description
        Log.config.error("projects not saved: \(reason)")
        failure = "Could not save the projects (\(reason))"
        return false
    }
}
