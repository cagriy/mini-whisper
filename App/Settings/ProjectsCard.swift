import MWConfig
import SwiftUI

/// Settings › Meetings' Projects card (design §5 UI: Settings › Meetings): the projects in a
/// bordered list, each with Make default, Edit and Delete on hover or focus, an inline editor, the
/// add row, Tag older meetings (v14 R22–R28), and the disclosure of what the summary request carries (R18).
struct ProjectsCard: View {
    let model: ProjectsModel
    /// Handed down by `MainView`, so the Meetings section that builds this card needs no change.
    @Environment(BackfillModel.self) private var backfill: BackfillModel?

    /// The row being edited, by its name when Edit was pressed.
    @State private var editing: String?
    @State private var nameDraft = ""
    @State private var hintDraft = ""
    @State private var addName = ""
    @State private var addHint = ""

    var body: some View {
        Card("Projects") {
            SettingRow.full(spacing: DS.Space.s4) {
                Text(
                    "The summary files each meeting under one of these, or suggests a new one. A hint tells it what"
                        + " belongs there."
                )
                .textStyle(.meta)
                .foregroundStyle(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                list
                if let failure = model.failure {
                    StatusLine(failure, .warning)
                }
                if let backfill, backfill.isVisible {
                    BackfillRow(model: backfill)
                }
                SettingsFootnote(
                    "Project names, hints and the tags in use are sent to Anthropic with each summary request. New"
                        + " meetings start on the default project; without one, the summary chooses."
                )
            }
        }
    }

    private var list: some View {
        let hairline = Rectangle().fill(DS.Colors.line).frame(height: DS.Size.hairline)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(model.rows) { row in
                if editing == row.name {
                    editor(row)
                } else {
                    ProjectRow(
                        row: row, disabled: model.isBusy,
                        toggleDefault: { Task { await model.setDefault(row.isDefault ? nil : row.name) } },
                        edit: { startEditing(row) },
                        delete: { Task { await model.requestDelete(row.name) } }
                    )
                }
                hairline
            }
            addRow
        }
        .padding(DS.Size.hairline)
        .background(RoundedRectangle(cornerRadius: DS.Radius.row).fill(DS.Colors.canvas))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.row).strokeBorder(DS.Colors.line))
    }

    private func editor(_ row: ProjectsModel.Row) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s3) {
            HStack(spacing: DS.Space.s4) {
                TextField("Name", text: $nameDraft, prompt: Text(""))
                    .labelsHidden()
                    .dsField()
                    .overlay {
                        if model.editError != nil {
                            RoundedRectangle(cornerRadius: DS.Radius.field).strokeBorder(DS.Colors.recording)
                        }
                    }
                    .frame(width: 170)
                    .onSubmit { save(row) }
                TextField("Hint for the summary (optional)", text: $hintDraft, prompt: Text(""))
                    .labelsHidden()
                    .fieldPlaceholder("Hint for the summary (optional)", shown: hintDraft.isEmpty)
                    .dsField()
                    .onSubmit { save(row) }
                Button("Cancel", action: stopEditing).buttonStyle(.pill(size: .small))
                Button("Save") { save(row) }.buttonStyle(.pill(.primary, size: .small))
            }
            .onExitCommand(perform: stopEditing)
            .onChange(of: nameDraft) { model.clearErrors() }
            if let error = model.editError {
                Text(error).textStyle(.meta).foregroundStyle(DS.Colors.recording)
            }
        }
        .disabled(model.isBusy)
        .padding(.vertical, DS.Space.s5)
        .padding(.horizontal, DS.Space.s6)
    }

    @ViewBuilder private var addRow: some View {
        if model.canAdd {
            VStack(alignment: .leading, spacing: DS.Space.s3) {
                HStack(spacing: DS.Space.s4) {
                    TextField("Add a project", text: $addName, prompt: Text(""))
                        .labelsHidden()
                        .fieldPlaceholder("Add a project", shown: addName.isEmpty)
                        .dsField()
                        .overlay {
                            if model.addError != nil {
                                RoundedRectangle(cornerRadius: DS.Radius.field).strokeBorder(DS.Colors.recording)
                            }
                        }
                        .frame(width: 170)
                        .onSubmit(add)
                    TextField("Hint for the summary (optional)", text: $addHint, prompt: Text(""))
                        .labelsHidden()
                        .fieldPlaceholder("Hint for the summary (optional)", shown: addHint.isEmpty)
                        .dsField()
                        .onSubmit(add)
                    Button("Add", action: add)
                        .buttonStyle(.pill(size: .small))
                        .disabled(ProjectName.sanitised(addName) == nil)
                }
                .onChange(of: addName) { model.clearErrors() }
                if let error = model.addError {
                    Text(error).textStyle(.meta).foregroundStyle(DS.Colors.recording)
                }
            }
            .padding(.vertical, DS.Space.s5)
            .padding(.horizontal, DS.Space.s6)
        } else {
            Text(ProjectsModel.fullText)
                .textStyle(.meta)
                .foregroundStyle(DS.Colors.textSecondary)
                .padding(.vertical, DS.Space.s5)
                .padding(.horizontal, DS.Space.s6)
        }
    }

    private func startEditing(_ row: ProjectsModel.Row) {
        model.clearErrors()
        nameDraft = row.name
        hintDraft = row.hint ?? ""
        editing = row.name
    }

    private func stopEditing() {
        model.clearErrors()
        editing = nil
    }

    private func save(_ row: ProjectsModel.Row) {
        let (name, hint) = (nameDraft, hintDraft)
        Task {
            if await model.save(row.name, name: name, hint: hint) { editing = nil }
        }
    }

    private func add() {
        let (name, hint) = (addName, addHint)
        Task {
            guard await model.add(name: name, hint: hint) else { return }
            addName = ""
            addHint = ""
        }
    }
}

/// One project: its name, the Default flag and its hint, with quiet actions in reserved space on
/// hover or focus, as a misheard spelling's Remove.
private struct ProjectRow: View {
    let row: ProjectsModel.Row
    let disabled: Bool
    let toggleDefault: () -> Void
    let edit: () -> Void
    let delete: () -> Void

    @State private var hovered = false
    @FocusState private var focused: Bool

    private var active: Bool { (hovered || focused) && !disabled }

    var body: some View {
        HStack(spacing: DS.Space.s5) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DS.Space.s4) {
                    Text(row.name).textStyle(.body.weight(.medium)).foregroundStyle(DS.Colors.text)
                    if row.isDefault { Chip("Default", .flag) }
                }
                Text(row.hintText)
                    .textStyle(.meta)
                    .foregroundStyle(row.hint == nil ? DS.Colors.textTertiary : DS.Colors.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Kept in the layout when hidden, so hovering never moves the row.
            HStack(spacing: DS.Space.s2) {
                Button(row.isDefault ? "Clear default" : "Make default", action: toggleDefault)
                Button("Edit", action: edit)
                Button("Delete", action: delete)
                    .buttonStyle(.pill(.quietAction, size: .small, tint: DS.Colors.recording))
            }
            .buttonStyle(.pill(.quietAction, size: .small))
            .focused($focused)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .disabled(disabled)
        }
        .frame(minHeight: 40)
        .padding(.vertical, DS.Space.s3)
        .padding(.horizontal, DS.Space.s6)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}

/// Tag older meetings (design v14 §5 Interfaces › Settings): the row while candidates remain or a
/// run is under way, and the run's line under it until the next visit.
private struct BackfillRow: View {
    let model: BackfillModel

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s4) {
            if model.showsRow {
                SettingRow("Tag older meetings", description: {
                    Text(model.description).textStyle(.meta)
                    if let key = model.keyLine {
                        Text(key).textStyle(.meta).foregroundStyle(DS.Colors.warn)
                    }
                }) {
                    Button("Tag Older Meetings…", action: model.requestRun)
                        .buttonStyle(.pill(size: .small))
                        .disabled(!model.canStart)
                }
            }
            switch model.status {
            case .progress(let text)?:
                StatusLine(text) {
                    Button("Cancel", action: model.cancel).buttonStyle(.pill(.quiet, size: .small))
                }
            case .info(let text)?: StatusLine(text, .info)
            case .warning(let text)?: StatusLine(text, .warning)
            case nil: EmptyView()
            }
        }
    }
}
