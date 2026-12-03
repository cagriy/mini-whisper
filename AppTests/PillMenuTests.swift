import AppKit
import Testing
@testable import MiniWhisper

/// The menu `PillMenu` opens, built without opening it.
@MainActor
@Suite struct PillMenuTests {
    @Test func oneMenuItemPerItemWithItsTitleAndEnabledState() {
        let menu = PillMenu.menu(for: [
            PillMenu.Item(title: "Alpha") {},
            PillMenu.Item(title: "Beta", enabled: false) {},
        ])

        #expect(menu.items.map(\.title) == ["Alpha", "Beta"])
        #expect(menu.items.map(\.isEnabled) == [true, false])
        #expect(!menu.autoenablesItems)
    }

    @Test func aSeparatedItemHasASeparatorAboveIt() throws {
        let menu = PillMenu.menu(for: [
            PillMenu.Item(title: "Alpha") {},
            PillMenu.Item(title: "No project", separated: true) {},
        ])

        try #require(menu.items.count == 3)
        #expect(!menu.items[0].isSeparatorItem)
        #expect(menu.items[1].isSeparatorItem)
        #expect(menu.items[2].title == "No project")
    }

    @Test func onlyCheckedItemsAreOn() {
        let menu = PillMenu.menu(for: [
            PillMenu.Item(title: "Alpha") {},
            PillMenu.Item(title: "Beta", checked: true) {},
            PillMenu.Item(title: "No project", separated: true, checked: false) {},
        ])

        #expect(menu.items.filter { !$0.isSeparatorItem }.map(\.state) == [.off, .on, .off])
    }

    @Test func anItemIsUncheckedByDefault() {
        #expect(!PillMenu.Item(title: "Alpha") {}.checked)
    }

    @Test func choosingAnItemRunsItsAction() throws {
        var chosen: [String] = []
        let menu = PillMenu.menu(for: [
            PillMenu.Item(title: "Alpha") { chosen.append("Alpha") },
            PillMenu.Item(title: "Beta", checked: true) { chosen.append("Beta") },
        ])

        let item = try #require(menu.items.last)
        let target = try #require(item.target as? NSObject)
        let action = try #require(item.action)
        target.perform(action, with: item)

        #expect(chosen == ["Beta"])
    }
}
