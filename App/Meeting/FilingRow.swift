import MWMeetings
import SwiftUI

/// The finished page's filing (design §5 UI: meeting pages, mockup Filing row): the project pill,
/// the tags as removable chips, + Tag, and the summary's project suggestion under them.
struct FilingRow: View {
    let model: MeetingWindowModel
    let actions: MeetingActions

    @State private var addingTag = false
    @State private var tagDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s5) {
            FlowLayout {
                ProjectPill(model: model, choose: actions.setProject)
                    .padding(.trailing, DS.Space.s3)
                ForEach(model.tags, id: \.self) { tag in
                    Chip(tag, remove: { actions.removeTag(tag) })
                }
                if model.canAddTag {
                    Chip("Tag", .add, action: {
                        tagDraft = ""
                        addingTag = true
                    })
                    .entryPopover(
                        isPresented: $addingTag, draft: $tagDraft, prompt: "Tag", limit: TagText.maximumLength,
                        hint: model.tagHint(for:), rows: tagRows(for:)
                    )
                }
            }
            if let suggestion = model.projectSuggestion {
                StatusLine(
                    Text("The summary suggests a new project: ") + Text(suggestion).fontWeight(.semibold), .info
                ) {
                    Button("Add project", action: actions.acceptProject).buttonStyle(.pill(size: .small))
                    Button("Dismiss", action: actions.dismissProject).buttonStyle(.pill(.quiet, size: .small))
                }
            }
        }
    }

    private func tagRows(for draft: String) -> [EntryPopover.Row] {
        model.tagSuggestions(for: draft).map { row in
            EntryPopover.Row(title: row.title, detail: row.detail) {
                addingTag = false
                actions.addTag(row.value)
            }
        }
    }
}
