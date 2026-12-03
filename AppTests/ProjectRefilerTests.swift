import Foundation
import MWConfig
import MWMeetings
import Testing
@testable import MiniWhisper

@MainActor
@Suite(.timeLimit(.minutes(1))) struct ProjectRefilerTests {
    private static let held: Set<UUID> = [UUID()]

    @MainActor
    private final class Steps {
        var log: [String] = []
        var config = Config()

        init() {
            config.addProject(name: "Northwind", hint: "")
            config.addProject(name: "Atlas", hint: "")
            config.setDefaultProject("Northwind")
        }
    }

    private func refiler(_ steps: Steps, storeFails failed: Int? = nil) -> ProjectRefiler {
        ProjectRefiler(
            refileOpen: { old, new in
                steps.log.append("open \(old) > \(new ?? "none")")
                return Self.held
            },
            refileStored: { old, new, skipping in
                steps.log.append("stored \(old) > \(new ?? "none")" + (skipping == Self.held ? " skipping held" : ""))
                if let failed { throw RefileError(failed: failed) }
                return 3
            },
            updateConfig: { change in
                change(&steps.config)
                steps.log.append("config")
            },
            changed: { steps.log.append("changed") }
        )
    }

    @Test func renameRefilesHeldSessionsThenStoredMeetingsThenTheConfig() async throws {
        let steps = Steps()

        try await refiler(steps).rename("Northwind", to: "Northwind rollout")

        #expect(steps.log == [
            "open Northwind > Northwind rollout", "stored Northwind > Northwind rollout skipping held", "config",
            "changed",
        ])
        #expect(steps.config.meetingProjects.map(\.name) == ["Northwind rollout", "Atlas"])
        #expect(steps.config.meetingDefaultProject == "Northwind rollout")
    }

    @Test func aStoreFailureStopsBeforeTheConfigAndReportsTheCount() async {
        let steps = Steps()

        await #expect(throws: RefileError(failed: 2)) {
            try await refiler(steps, storeFails: 2).rename("Northwind", to: "Northwind rollout")
        }

        // The meetings refiled before the failure are shown; the project keeps its name for a retry.
        #expect(steps.log == [
            "open Northwind > Northwind rollout", "stored Northwind > Northwind rollout skipping held", "changed",
        ])
        #expect(steps.config.meetingProjects.map(\.name) == ["Northwind", "Atlas"])
    }

    @Test func deleteUnassignsThenRemovesTheProjectAndTheDefault() async throws {
        let steps = Steps()

        try await refiler(steps).delete("northwind")

        #expect(steps.log == ["open northwind > none", "stored northwind > none skipping held", "config", "changed"])
        #expect(steps.config.meetingProjects.map(\.name) == ["Atlas"])
        #expect(steps.config.meetingDefaultProject == nil)
    }
}
