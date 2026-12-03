import SwiftUI

/// A small outlined label, with a dot when it reports a state, a leading symbol, or a remove mark
/// when it is one of a list the user edits. An Add chip is a button that adds to such a list.
struct Chip: View {
    enum Kind {
        case plain
        /// A green dot: capturing.
        case active
        /// A grey dot: paused or ended.
        case inactive
        /// The text and its dot in the warning colour.
        case warning
        /// The filled TEST chip of a test call.
        case test
        /// Filled and in the primary text colour: how a meeting ended.
        case flag
        /// A dashed outline and a leading plus: adds an entry (decision 93).
        case add
    }

    private let text: AttributedString
    private let kind: Kind
    private let symbol: String?
    private let remove: (() -> Void)?
    private let action: (() -> Void)?

    init(
        _ text: String, _ kind: Kind = .plain, symbol: String? = nil, remove: (() -> Void)? = nil,
        action: (() -> Void)? = nil
    ) {
        self.init(AttributedString(text), kind, symbol: symbol, remove: remove, action: action)
    }

    /// Text with runs of its own, such as a search result's marked query.
    init(
        _ text: AttributedString, _ kind: Kind = .plain, symbol: String? = nil, remove: (() -> Void)? = nil,
        action: (() -> Void)? = nil
    ) {
        self.text = text
        self.kind = kind
        self.symbol = kind == .add ? symbol ?? "plus" : symbol
        self.remove = remove
        self.action = action
    }

    private var dot: Color? {
        switch kind {
        case .plain, .test, .flag, .add: nil
        case .active: DS.Colors.ok
        case .inactive: DS.Colors.textTertiary
        case .warning: DS.Colors.warn
        }
    }

    private var foreground: Color {
        switch kind {
        case .plain, .active, .inactive, .add: DS.Colors.textSecondary
        case .warning: DS.Colors.warn
        case .test: DS.Colors.testText
        case .flag: DS.Colors.text
        }
    }

    private var fill: Color? {
        switch kind {
        case .plain, .active, .inactive, .warning, .add: nil
        case .test: DS.Colors.testFill
        case .flag: DS.Colors.sidebar
        }
    }

    var body: some View {
        if let action {
            Button(action: action) { label }
                .buttonStyle(.plain)
                .contentShape(Capsule())
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: DS.Space.s3) {
            if let dot {
                Circle().fill(dot).frame(width: 6, height: 6)
            }
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .accessibilityHidden(true)
            }
            Text(text)
            if let remove {
                Button(action: remove) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(String(text.characters))")
            }
        }
        .font(DS.TextStyle.label.font)
        .lineLimit(1)
        .foregroundStyle(foreground)
        .padding(.horizontal, 9 + DS.Size.hairline)
        .frame(height: 22)
        .background {
            if let fill { Capsule().fill(fill) }
            switch kind {
            case .test: EmptyView()
            case .add: DashedCapsule()
            case .plain, .active, .inactive, .warning, .flag: Capsule().strokeBorder(DS.Colors.line)
            }
        }
        .fixedSize()
    }
}
