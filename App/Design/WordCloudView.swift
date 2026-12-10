import MWStats
import SwiftUI

/// The word cloud (design §5 Interfaces › Graph page › Words; `DESIGN.md` Word cloud): words in the
/// display serif at four sizes by rank band, summary-heading words in `color.accent`, each a button.
/// Drawn in the cloud's own order and read heaviest first.
struct WordCloudView: View {
    let cloud: WordCloud
    let search: (String) -> Void

    /// False until the words have faded in.
    @State private var shown: Bool

    /// `fades` plays the words in with `TimelineMotion.fade`; otherwise they show at once.
    init(cloud: WordCloud, fades: Bool, search: @escaping (String) -> Void) {
        self.cloud = cloud
        self.search = search
        _shown = State(initialValue: !fades)
    }

    var body: some View {
        FlowLayout(spacing: DS.Space.s7, lineSpacing: DS.Space.s1, centred: true, baselines: true) {
            ForEach(Array(cloud.terms.enumerated()), id: \.element.term) { index, term in
                WordButton(term: term) { search(term.term) }
                    .timelineFade(index)
                    .accessibilitySortPriority(Self.priority(term))
            }
        }
        .padding(.vertical, DS.Space.s3)
        .frame(maxWidth: .infinity)
        .environment(\.timelinePlay, TimelinePlay(played: shown, delay: 0))
        .accessibilityElement(children: .contain)
        .onAppear { shown = true }
    }

    static func style(_ band: WordCloud.Band) -> DS.TextStyle {
        switch band {
        case .top: .display
        case .second: .title
        case .third: .titleDialog
        case .rest: .cloudSmall
        }
    }

    /// Heading words in the accent; the two largest bands in `color.text`, the rest secondary.
    static func colour(_ term: WordCloud.Term) -> Color {
        if term.isTopic { return DS.Colors.accent }
        switch term.band {
        case .top, .second: return DS.Colors.text
        case .third, .rest: return DS.Colors.textSecondary
        }
    }

    /// VoiceOver reads higher first: the heaviest word, rank 0, leads.
    static func priority(_ term: WordCloud.Term) -> Double {
        -Double(term.rank)
    }
}

/// One word, underlined while hovered.
private struct WordButton: View {
    let term: WordCloud.Term
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(term.term)
                .textStyle(WordCloudView.style(term.band))
                .foregroundStyle(WordCloudView.colour(term))
                .underline(hovered)
                .fixedSize()
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
