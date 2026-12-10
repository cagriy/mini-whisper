import MWConfig
import SwiftUI

/// Words (design §5 Interfaces › Graph page › Words, States; R18, R19, R21): the cloud of the top N
/// terms in the range with its stepper, or the line saying there are not enough words yet.
struct WordsPanel: View {
    @Bindable var model: GraphModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let cloud = model.content?.cloud
        TimelinePanel("Words") {
            Spacer(minLength: 0)
            if cloud != nil {
                StepperPill(
                    title: "Words",
                    value: Binding(get: { model.cloudWords }, set: { count in Task { await model.setCloudWords(count) } }),
                    range: Config.graphCloudWordsRange, step: 10, label: Self.label(model.cloudWords)
                )
            }
        } content: {
            if let cloud {
                // A new opening fades the words in once; a return shows them as they were (R3).
                WordCloudView(
                    cloud: cloud, fades: !reduceMotion && model.wordsPlayed != model.playID, search: model.search
                )
                .id(model.playID)
                .onAppear { model.wordsPlayed = model.playID }
                Text(
                    "The nouns heard most in the meetings you keep. Words from summary headings are in blue. Names of"
                        + " people are left out. Click a word to search for it."
                )
                .textStyle(.meta)
                .foregroundStyle(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            } else if let hint = model.cloudHint {
                Text(hint)
                    .textStyle(.body)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .padding(.vertical, DS.Space.s8)
            }
        }
    }

    /// The stepper's figure, "40 words".
    static func label(_ count: Int) -> String {
        "\(count) words"
    }
}
