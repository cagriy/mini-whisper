import Testing
@testable import MiniWhisper

/// Return in an `EntryPopover` runs a row built from the draft as it stands, never one built
/// from an earlier keystroke (bug: New project "12345" was created as "1234").
@MainActor
@Suite struct EntryPopoverTests {
    @Test func returnRunsTheHighlightedRowBuiltFromTheCurrentDraft() {
        var created: [String] = []
        let rows: @MainActor (String) -> [EntryPopover.Row] = { draft in
            [EntryPopover.Row(title: "Create “\(draft)”") { created.append(draft) }]
        }

        let ran = EntryPopover.submit(draft: "12345", highlighted: 0, rows: rows)

        #expect(ran)
        #expect(created == ["12345"])
    }

    @Test func returnRunsTheRowTheArrowsMovedTo() {
        var chosen: [String] = []
        let rows: @MainActor (String) -> [EntryPopover.Row] = { draft in
            ["a", "b"].map { value in EntryPopover.Row(title: value) { chosen.append(value + draft) } }
        }

        EntryPopover.submit(draft: "x", highlighted: 1, rows: rows)

        #expect(chosen == ["bx"])
    }

    @Test func returnWithNoRowForTheDraftDoesNothing() {
        let ran = EntryPopover.submit(draft: "", highlighted: 0) { _ in [] }

        #expect(!ran)
    }
}
