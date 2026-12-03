import AppKit
import SwiftUI

/// A pill that opens a menu, as `Export ▾` does. A SwiftUI `Menu` on macOS ignores a custom
/// button style, so the menu is AppKit's, opened under the pointer.
struct PillMenu: View {
    struct Item {
        let title: String
        var enabled = true
        /// A separator goes above it.
        var separated = false
        /// Drawn as the menu item's on state: the choice the menu holds.
        var checked = false
        let action: @MainActor () -> Void
    }

    /// Decision 94: a menu holding a choice is Set; one waiting for a choice is Empty.
    enum Appearance {
        /// Outlined, as every other secondary pill.
        case plain
        /// Tinted with the accent, no outline.
        case set
        /// A dashed outline and the secondary label.
        case empty
    }

    let title: String
    var size = PillButtonStyle.Size.small
    var appearance = Appearance.plain
    /// An SF Symbol before the title.
    var symbol: String?
    /// Read when the menu opens.
    let items: () -> [Item]

    var body: some View {
        Button { Self.popUp(items()) } label: {
            HStack(spacing: DS.Space.s2) {
                if let symbol {
                    Image(systemName: symbol).accessibilityHidden(true)
                }
                Text(title)
                Image(systemName: "chevron.down").font(DS.TextStyle.label.font)
            }
        }
        .buttonStyle(style)
        .background {
            if appearance == .set { Capsule().fill(DS.Colors.accentSoft) }
        }
        .overlay {
            if appearance == .empty { DashedCapsule() }
        }
    }

    private var style: PillButtonStyle {
        switch appearance {
        case .plain: .pill(size: size)
        case .set: .pill(.quiet, size: size, tint: DS.Colors.accent)
        case .empty: .pill(.quiet, size: size)
        }
    }

    /// The menu `popUp` opens.
    static func menu(for items: [Item]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in items {
            if item.separated { menu.addItem(.separator()) }
            let handler = Handler(item.action)
            let entry = NSMenuItem(title: item.title, action: #selector(Handler.run), keyEquivalent: "")
            entry.target = handler
            // A menu item holds its target weakly.
            entry.representedObject = handler
            entry.isEnabled = item.enabled
            entry.state = item.checked ? .on : .off
            menu.addItem(entry)
        }
        return menu
    }

    /// Opens `items` as a menu under the pointer, for a button styled otherwise.
    static func popUp(_ items: [Item]) {
        menu(for: items).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

/// The hairline outline of the Empty pill and the Add chip, dashed (decisions 93 and 94).
struct DashedCapsule: View {
    var body: some View {
        Capsule().strokeBorder(DS.Colors.line, style: StrokeStyle(lineWidth: DS.Size.hairline, dash: [3, 2]))
    }
}

@MainActor
private final class Handler: NSObject {
    private let action: @MainActor () -> Void

    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    @objc func run() { action() }
}
