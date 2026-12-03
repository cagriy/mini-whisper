import Foundation
import MWConfig
import MWMeetings
import Testing
@testable import MiniWhisper

@MainActor
@Suite(.timeLimit(.minutes(1))) struct ProjectsModelTests {
    /// Holds the store sweep until `open()`.
    @MainActor
    private final class Gate {
        private var isOpen = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private(set) var waiting = false

        func wait() async {
            guard !isOpen else { return }
            waiting = true
            await withCheckedContinuation { waiters.append($0) }
        }

        func open() {
            isOpen = true
            waiters.forEach { $0.resume() }
            waiters = []
        }
    }

    @MainActor
    private final class Calls {
        var sweeps: [(old: String, new: String?)] = []
        var storeFails: Int?
        var gate: Gate?
        var counts: [String: Int] = [:]
    }

    private struct Fixture {
        let store: ConfigStore
        let directory: URL
        let calls: Calls
        let model: ProjectsModel
    }

    private func fixture(_ configure: (inout Config) -> Void = { _ in }) async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mw-projects-\(UUID().uuidString)", isDirectory: true)
        let store = ConfigStore(directory: directory)
        var seeded = Config()
        configure(&seeded)
        let projects = seeded.meetingProjects
        let defaultProject = seeded.meetingDefaultProject
        try await store.update { @Sendable in
            $0.meetingProjects = projects
            $0.meetingDefaultProject = defaultProject
        }
        let calls = Calls()
        let refiler = ProjectRefiler(
            refileOpen: { _, _ in [] },
            refileStored: { old, new, _ in
                calls.sweeps.append((old, new))
                await calls.gate?.wait()
                if let failed = calls.storeFails { throw RefileError(failed: failed) }
                return 1
            },
            updateConfig: { change in try await store.update(change) },
            changed: {}
        )
        let model = ProjectsModel(
            config: await store.load(), store: store,
            deps: ProjectsModel.Dependencies(refiler: refiler, meetingCount: { calls.counts[$0] ?? 0 })
        )
        return Fixture(store: store, directory: directory, calls: calls, model: model)
    }

    private static func seed(_ config: inout Config) {
        config.addProject(name: "Website refresh", hint: "Site redesign and copy.")
        config.addProject(name: "hiring 2027", hint: "")
        config.addProject(name: "Northwind rollout", hint: "The Northwind customer launch.")
        config.setDefaultProject("Northwind rollout")
    }

    @Test func rowsAreSortedWithTheirHintAndTheDefault() async throws {
        let fixture = try await fixture(Self.seed)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        #expect(fixture.model.rows == [
            ProjectsModel.Row(name: "hiring 2027", hint: nil, isDefault: false),
            ProjectsModel.Row(name: "Northwind rollout", hint: "The Northwind customer launch.", isDefault: true),
            ProjectsModel.Row(name: "Website refresh", hint: "Site redesign and copy.", isDefault: false),
        ])
        #expect(fixture.model.rows.map(\.hintText) == [
            "No hint", "The Northwind customer launch.", "Site redesign and copy.",
        ])
    }

    @Test func addSavesWithAndWithoutAHint() async throws {
        let fixture = try await fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        #expect(await fixture.model.add(name: " Atlas ", hint: ""))
        #expect(await fixture.model.add(name: "Billing", hint: "Invoices and refunds."))

        #expect(fixture.model.rows.map(\.name) == ["Atlas", "Billing"])
        #expect(await fixture.store.load().meetingProjects == [
            MeetingProject(name: "Atlas"), MeetingProject(name: "Billing", hint: "Invoices and refunds."),
        ])
        #expect(await fixture.model.add(name: "  ", hint: "x") == false)
        #expect(fixture.calls.sweeps.isEmpty)
    }

    @Test func aDuplicateNameIsRefusedOnAddAndRenameAndNothingIsSaved() async throws {
        let fixture = try await fixture(Self.seed)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = await fixture.store.load()

        #expect(await fixture.model.add(name: "HIRING 2027", hint: "") == false)
        #expect(fixture.model.addError == "A project with this name exists")

        #expect(await fixture.model.save("Website refresh", name: "northwind rollout", hint: "") == false)
        #expect(fixture.model.editError == "A project with this name exists")

        #expect(await fixture.store.load() == before)
        #expect(fixture.calls.sweeps.isEmpty)
        fixture.model.clearErrors()
        #expect(fixture.model.addError == nil)
        #expect(fixture.model.editError == nil)
    }

    @Test func renameSweepsAndRenamesTheProjectAndItsDefault() async throws {
        let fixture = try await fixture(Self.seed)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        #expect(await fixture.model.save("Northwind rollout", name: "Northwind", hint: "Launch."))

        #expect(fixture.calls.sweeps.map(\.old) == ["Northwind rollout"])
        #expect(fixture.calls.sweeps.map(\.new) == ["Northwind"])
        let config = await fixture.store.load()
        #expect(config.meetingProjects.map(\.name) == ["Website refresh", "hiring 2027", "Northwind"])
        #expect(config.meetingProjects.last?.hint == "Launch.")
        #expect(config.meetingDefaultProject == "Northwind")
        #expect(fixture.model.rows.map(\.name) == ["hiring 2027", "Northwind", "Website refresh"])
    }

    @Test func editingOnlyTheHintWritesTheConfigWithoutASweep() async throws {
        let fixture = try await fixture(Self.seed)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        #expect(await fixture.model.save("hiring 2027", name: "hiring 2027", hint: "Interviews and debriefs."))

        #expect(fixture.calls.sweeps.isEmpty)
        #expect(await fixture.store.load().meetingProjects.map(\.hint) == [
            "Site redesign and copy.", "Interviews and debriefs.", "The Northwind customer launch.",
        ])
        #expect(fixture.model.rows.first?.hint == "Interviews and debriefs.")
    }

    @Test func makeAndClearTheDefault() async throws {
        let fixture = try await fixture(Self.seed)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        await fixture.model.setDefault("Website refresh")
        #expect(await fixture.store.load().meetingDefaultProject == "Website refresh")
        #expect(fixture.model.rows.filter(\.isDefault).map(\.name) == ["Website refresh"])

        await fixture.model.setDefault(nil)
        #expect(await fixture.store.load().meetingDefaultProject == nil)
        #expect(fixture.model.rows.contains(where: \.isDefault) == false)
        #expect(fixture.calls.sweeps.isEmpty)
    }

    @Test func deleteAsksWithTheMeetingCountThenUnassigns() async throws {
        let fixture = try await fixture(Self.seed)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.calls.counts = ["hiring 2027": 4, "Website refresh": 1]

        await fixture.model.requestDelete("hiring 2027")
        #expect(fixture.model.pendingDelete == ProjectsModel.DeletePrompt(
            name: "hiring 2027", title: "Delete “hiring 2027”?",
            message: "4 meetings become unassigned. Their tags stay."
        ))
        fixture.model.cancelDelete()
        #expect(fixture.model.pendingDelete == nil)

        await fixture.model.requestDelete("Website refresh")
        #expect(fixture.model.pendingDelete?.message == "1 meeting becomes unassigned. Its tags stay.")
        await fixture.model.requestDelete("Northwind rollout")
        #expect(fixture.model.pendingDelete?.message == "No meetings are filed under it.")

        await fixture.model.confirmDelete()
        #expect(fixture.model.pendingDelete == nil)
        #expect(fixture.calls.sweeps.map(\.old) == ["Northwind rollout"])
        #expect(fixture.calls.sweeps.map(\.new) == [nil])
        let config = await fixture.store.load()
        #expect(config.meetingProjects.map(\.name) == ["Website refresh", "hiring 2027"])
        #expect(config.meetingDefaultProject == nil)
        #expect(fixture.model.rows.map(\.name) == ["hiring 2027", "Website refresh"])
    }

    @Test func theAddRowGivesWayAtOneHundredProjects() async throws {
        let fixture = try await fixture { config in
            for index in 1...99 { config.addProject(name: "Project \(index)", hint: "") }
        }
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        #expect(fixture.model.canAdd)

        #expect(await fixture.model.add(name: "Project 100", hint: ""))

        #expect(fixture.model.canAdd == false)
        #expect(await fixture.model.add(name: "Project 101", hint: "") == false)
        #expect(await fixture.store.load().meetingProjects.count == 100)
        #expect(ProjectsModel.fullText == "Up to 100 projects.")
    }

    @Test func controlsAreDisabledWhileASweepRuns() async throws {
        let fixture = try await fixture(Self.seed)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let gate = Gate()
        fixture.calls.gate = gate
        #expect(fixture.model.isBusy == false)

        let rename = Task { await fixture.model.save("hiring 2027", name: "Hiring 2028", hint: "") }
        while !gate.waiting { await Task.yield() }
        #expect(fixture.model.isBusy)
        gate.open()
        #expect(await rename.value)

        #expect(fixture.model.isBusy == false)
    }

    @Test func aFailedSweepShowsTheCountAndLeavesTheConfig() async throws {
        let fixture = try await fixture(Self.seed)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = await fixture.store.load()
        fixture.calls.storeFails = 2

        #expect(await fixture.model.save("hiring 2027", name: "Hiring 2028", hint: "") == false)

        #expect(fixture.model.failure == "Couldn't update 2 meetings. Try again.")
        #expect(await fixture.store.load() == before)
        #expect(fixture.model.isBusy == false)

        fixture.calls.storeFails = nil
        #expect(await fixture.model.save("hiring 2027", name: "Hiring 2028", hint: ""))
        #expect(fixture.model.failure == nil)
    }

    @Test func refreshReplacesTheRows() async throws {
        let fixture = try await fixture(Self.seed)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var config = Config()
        config.addProject(name: "Atlas", hint: "")

        fixture.model.refresh(from: config)

        #expect(fixture.model.rows == [ProjectsModel.Row(name: "Atlas", hint: nil, isDefault: false)])
    }
}
