import MWConfig
import SwiftUI

/// The project control (design §5 UI: meeting pages): a pill menu of the configured projects,
/// No project and New project…, which opens a field. Set while a project is assigned, Empty
/// otherwise (decision 94). Shared by the chooser, the live header and the finished page.
struct ProjectPill: View {
    let model: MeetingWindowModel
    /// A project by name, or nil for No project.
    let choose: @MainActor (String?) -> Void

    @State private var creating = false
    @State private var draft = ""

    var body: some View {
        if let pill = model.projectPill {
            PillMenu(title: pill.title, size: .small, appearance: pill.isSet ? .set : .empty, symbol: "folder") {
                // Read when the menu opens, so a project added in Settings is listed.
                (model.projectPill?.items ?? []).map { item in
                    PillMenu.Item(title: item.title, separated: item.separated, checked: item.checked) {
                        select(item.choice)
                    }
                }
            }
            .entryPopover(
                isPresented: $creating, draft: $draft, prompt: "Project name", limit: ProjectName.maximumLength,
                rows: rows(for:)
            )
        }
    }

    private func rows(for draft: String) -> [EntryPopover.Row] {
        guard let row = model.newProjectRow(for: draft) else { return [] }
        return [EntryPopover.Row(title: row.title) {
            creating = false
            choose(row.value)
        }]
    }

    private func select(_ choice: MeetingWindowModel.ProjectPillState.Choice) {
        switch choice {
        case .project(let name): choose(name)
        case .none: choose(nil)
        case .new:
            draft = ""
            creating = true
        }
    }
}
