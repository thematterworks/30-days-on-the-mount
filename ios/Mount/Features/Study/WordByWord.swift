import SwiftUI

/// The chosen verses word by word: the BSB's English with the Hebrew or Greek
/// beneath each word, or the original order with the English beneath, the way
/// an interlinear reads. Tap a word for its card.
///
/// Everything here comes from the Berean interlinear tables. Nothing is
/// generated.
struct WordByWordView: View {
    let verses: [VerseID]
    /// Leaves the study for a verse in the Bible.
    let onOpenVerse: (VerseID) -> Void

    @Environment(AppModel.self) private var model
    @State private var words: [InterlinearWord] = []
    @State private var originalOrder = false
    @State private var chosen: InterlinearWord?

    private var language: OriginalLanguage? { words.lazy.compactMap(\.form?.language).first }

    var body: some View {
        if !words.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Word by word").zoeLabelStyle()
                    Spacer()
                    if let language {
                        Button {
                            withAnimation(.smooth(duration: 0.3)) { originalOrder.toggle() }
                        } label: {
                            Label(originalOrder ? "English order" : "\(language.name) order", systemImage: "arrow.left.arrow.right")
                                .font(.zoeSerif(.footnote))
                                .foregroundStyle(Zoe.peach)
                        }
                        .buttonStyle(.plain)
                    }
                }

                ForEach(verses, id: \.self) { verse in
                    let line = shown(in: verse)
                    if !line.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            if verses.count > 1 {
                                Text(model.bible.label(for: verse)).zoeLabelStyle(Zoe.peach)
                            }
                            FlowLayout(spacing: 8, lineSpacing: 10, rightToLeft: originalOrder && language?.readsRightToLeft == true) {
                                ForEach(line) { word in
                                    WordChip(word: word, originalFirst: originalOrder) { chosen = word }
                                }
                            }
                        }
                    }
                }

                Text("Tap a word to study it. Words in [brackets] were supplied by the translators.")
                    .font(.zoeSerif(.footnote).italic())
                    .foregroundStyle(Zoe.inkMuted)
            }
            .sheet(item: $chosen) { word in
                WordCard(word: word, onOpenVerse: onOpenVerse)
            }
        } else {
            Color.clear.frame(height: 0)
                .task(id: verses) { await load() }
        }
    }

    /// English order shows the words the BSB translates; the original order
    /// shows every word, including the ones English leaves unsaid.
    private func shown(in verse: VerseID) -> [InterlinearWord] {
        let inVerse = words.filter { $0.verse == verse }
        return originalOrder
            ? inVerse.filter { $0.form != nil }.sorted { $0.originalOrder < $1.originalOrder }
            : inVerse.filter(\.isTranslated)
    }

    private func load() async {
        words = (try? await model.bible.interlinear(verses)) ?? []
    }
}

/// One word: the English, the original beneath it and how it sounds.
private struct WordChip: View {
    let word: InterlinearWord
    let originalFirst: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                if originalFirst {
                    original
                    english.font(.zoeSerif(.subheadline)).foregroundStyle(Zoe.ink.opacity(0.85))
                } else {
                    english.font(.zoeSerif(.body)).foregroundStyle(Zoe.ink)
                    original
                }
                if let form = word.form, !form.transliteration.isEmpty {
                    Text(form.transliteration)
                        .font(.zoeSerif(.caption).italic())
                        .foregroundStyle(Zoe.inkMuted)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(word.form == nil)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Opens a study of this word")
    }

    private var english: Text {
        Text(word.isTranslated ? word.before + word.english + word.after : (word.english == "-" ? "–" : "…"))
    }

    @ViewBuilder private var original: some View {
        if let form = word.form {
            Text(form.original)
                .font(.system(size: 20, design: .serif))
                .foregroundStyle(Zoe.peach)
        }
    }

    private var accessibilityText: String {
        guard let form = word.form else { return word.english }
        return "\(word.isTranslated ? word.english : "untranslated"), \(form.language.name) \(form.transliteration)"
    }
}

/// Lays its children out in lines, wrapping when a line is full: left to
/// right, or right to left for Hebrew in its own order.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 10
    var rightToLeft = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(for: subviews, width: proposal.width ?? .infinity)
        let height = lines.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: proposal.width ?? lines.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(for: subviews, width: bounds.width) {
            var x = rightToLeft ? bounds.maxX : bounds.minX
            for (index, size) in zip(line.indices, line.sizes) {
                if rightToLeft { x -= size.width }
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
                x += rightToLeft ? -spacing : size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(for subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var current = Line()
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            if size.width > width { size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                lines.append(current)
                current = Line()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
            current.sizes.append(size)
        }
        if !current.indices.isEmpty { lines.append(current) }
        return lines
    }
}
