import SwiftUI

/// A field over a short list of rows, in a popover anchored to the control it modifies: how
/// New project… and + Tag take a name. Return runs the highlighted row, the first unless ↑ or ↓
/// moved it; Escape closes.
struct EntryPopover: ViewModifier {
    struct Row {
        let title: String
        /// Quiet text at the row's trailing edge, such as a count.
        var detail: String?
        let action: @MainActor () -> Void
    }

    @Binding var isPresented: Bool
    @Binding var draft: String
    let prompt: String
    /// The most characters the field takes.
    let limit: Int
    /// The rows for a draft. Built inside the popover from its own draft, so Return never runs a
    /// row made from an earlier keystroke: a popover's content can lag its parent by an update.
    let rows: @MainActor (String) -> [Row]
    /// Shown under the field in the warning colour, such as why the draft cannot be added.
    var hint: @MainActor (String) -> String? = { _ in nil }

    /// Runs the highlighted row built from `draft`; false when there is none.
    @discardableResult
    static func submit(draft: String, highlighted: Int, rows: @MainActor (String) -> [Row]) -> Bool {
        let current = rows(draft)
        guard current.indices.contains(highlighted) else { return false }
        current[highlighted].action()
        return true
    }

    func body(content: Content) -> some View {
        content.popover(isPresented: $isPresented, arrowEdge: .bottom) {
            Panel(isPresented: $isPresented, draft: $draft, prompt: prompt, limit: limit, rows: rows, hint: hint)
        }
    }

    private struct Panel: View {
        @Binding var isPresented: Bool
        @Binding var draft: String
        let prompt: String
        let limit: Int
        let rows: @MainActor (String) -> [Row]
        let hint: @MainActor (String) -> String?

        @State private var highlighted = 0
        @FocusState private var focused: Bool

        private static let width: CGFloat = 240

        var body: some View {
            let rows = self.rows(draft)
            VStack(alignment: .leading, spacing: DS.Space.s3) {
                TextField(prompt, text: $draft, prompt: Text(""))
                    .fieldPlaceholder(prompt, shown: draft.isEmpty)
                    .dsField()
                    .focused($focused)
                    .onSubmit(runHighlighted)
                    .onExitCommand { isPresented = false }
                    .onKeyPress(.upArrow) { move(by: -1) }
                    .onKeyPress(.downArrow) { move(by: 1) }
                    .onChange(of: draft) {
                        if draft.count > limit { draft = String(draft.prefix(limit)) }
                        highlighted = 0
                    }
                if let hint = hint(draft) {
                    Text(hint)
                        .textStyle(.meta)
                        .foregroundStyle(DS.Colors.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !rows.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(rows.indices, id: \.self) { index in
                            row(rows[index], highlighted: index == highlighted)
                                .onHover { if $0 { highlighted = index } }
                        }
                    }
                }
            }
            .frame(width: Self.width, alignment: .leading)
            .padding(DS.Space.s4)
            .onAppear { focused = true }
        }

        private func row(_ row: Row, highlighted: Bool) -> some View {
            Button(action: row.action) {
                HStack(spacing: DS.Space.s4) {
                    Text(row.title)
                        .foregroundStyle(DS.Colors.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    if let detail = row.detail {
                        Text(detail).foregroundStyle(DS.Colors.textTertiary).monospacedDigit()
                    }
                }
                .textStyle(.body)
                .padding(.horizontal, DS.Space.s4)
                .padding(.vertical, DS.Space.s2)
                .background {
                    if highlighted { RoundedRectangle(cornerRadius: DS.Radius.small).fill(DS.Colors.hover) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }

        private func move(by step: Int) -> KeyPress.Result {
            let count = rows(draft).count
            guard count > 0 else { return .ignored }
            highlighted = min(max(highlighted + step, 0), count - 1)
            return .handled
        }

        private func runHighlighted() {
            EntryPopover.submit(draft: draft, highlighted: highlighted, rows: rows)
        }
    }
}

extension View {
    /// Shows an `EntryPopover` while `isPresented` is true.
    func entryPopover(
        isPresented: Binding<Bool>, draft: Binding<String>, prompt: String, limit: Int,
        hint: @escaping @MainActor (String) -> String? = { _ in nil },
        rows: @escaping @MainActor (String) -> [EntryPopover.Row]
    ) -> some View {
        modifier(EntryPopover(
            isPresented: isPresented, draft: draft, prompt: prompt, limit: limit, rows: rows, hint: hint
        ))
    }
}
