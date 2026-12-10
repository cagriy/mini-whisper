import SwiftUI

/// A page with nothing to show yet: the cloud-and-pulse mark, a title, what will appear here, and an
/// optional action under them.
struct EmptyState<Action: View>: View {
    private let title: String
    private let message: String
    private let action: Action

    init(_ title: String, message: String, @ViewBuilder action: () -> Action) {
        self.title = title
        self.message = message
        self.action = action()
    }

    init(_ title: String, message: String) where Action == EmptyView {
        self.init(title, message: message) { EmptyView() }
    }

    var body: some View {
        VStack(spacing: DS.Space.s5) {
            CloudPulseMark()
                .stroke(DS.Colors.accent, style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                .frame(width: 72, height: 48)
                .accessibilityHidden(true)
            Text(title)
                .textStyle(.title)
                .foregroundStyle(DS.Colors.text)
            Text(message)
                .textStyle(.body)
                .foregroundStyle(DS.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            action
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Space.s10)
    }
}
