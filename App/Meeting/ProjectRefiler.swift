import Foundation
import MWConfig

/// A project renamed or deleted in Settings, end to end (design §5 Control flow, Rename in
/// Settings): the sessions holding a meeting, then the stored meetings they do not hold, then the
/// config. A store failure stops before the config, so the project keeps its name for a retry.
@MainActor
struct ProjectRefiler {
    /// Refiles every held session; returns their meetings' ids.
    var refileOpen: @MainActor (_ old: String, _ new: String?) async -> Set<UUID> = { _, _ in [] }
    /// Refiles the stored meetings not skipped; throws `RefileError` when some could not be.
    var refileStored: @MainActor (_ old: String, _ new: String?, _ skipping: Set<UUID>) async throws -> Int = {
        _, _, _ in 0
    }
    var updateConfig: @MainActor (_ change: @escaping @Sendable (inout Config) -> Void) async throws -> Void = { _ in }
    /// The meetings list and Search follow.
    var changed: @MainActor () -> Void = {}

    func rename(_ old: String, to new: String) async throws {
        try await refile(old, to: new) { $0.renameProject(old, to: new) }
    }

    /// Unassigns the project's meetings and removes it, and the default with it.
    func delete(_ name: String) async throws {
        try await refile(name, to: nil) { $0.removeProject(name) }
    }

    private func refile(
        _ old: String, to new: String?, config change: @escaping @Sendable (inout Config) -> Void
    ) async throws {
        let held = await refileOpen(old, new)
        // Meetings may have changed even when a later step fails.
        defer { changed() }
        _ = try await refileStored(old, new, held)
        try await updateConfig(change)
    }
}
