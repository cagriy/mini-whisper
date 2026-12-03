import SwiftUI

/// An in-window confirmation: a card over a scrim that covers what it is laid over.
/// Return confirms; Esc and a click on the scrim cancel.
struct DSDialog: View {
    let title: String
    var message: String?
    /// The filled button's title.
    let confirmTitle: String
    var cancelTitle = "Cancel"
    /// Set for a destructive confirm: an outlined pill with its label in this colour, not filled.
    var confirmTint: Color?
    let confirm: () -> Void
    let cancel: () -> Void

    var body: some View {
        ZStack {
            DS.Colors.scrim
                .contentShape(Rectangle())
                .onTapGesture(perform: cancel)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DS.Space.s4) {
                Text(title)
                    .textStyle(.titleDialog)
                    .foregroundStyle(DS.Colors.text)
                    .accessibilityAddTraits(.isHeader)
                if let message {
                    Text(message)
                        .textStyle(.body)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: DS.Space.s4) {
                    Spacer(minLength: 0)
                    Button(cancelTitle, action: cancel)
                        .buttonStyle(.pill())
                        .keyboardShortcut(.cancelAction)
                    Button(confirmTitle, action: confirm)
                        .buttonStyle(.pill(confirmTint == nil ? .primary : .secondary, tint: confirmTint))
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.top, DS.Space.s5)
            }
            .dialogCard()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isModal)
        }
    }
}

extension View {
    /// The Dialog card around the content, lifted by `shadow.dialog`.
    func dialogCard() -> some View {
        padding(22 + DS.Size.hairline)
            .frame(width: 380)
            .background(RoundedRectangle(cornerRadius: DS.Radius.card).fill(DS.Colors.card).dialogShadow())
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card).strokeBorder(DS.Colors.line))
    }
}
