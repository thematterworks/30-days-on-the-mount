import SwiftUI

/// A word study laid out the way an interlinear student works through a word
/// on Bible Hub: the word as it stands in this verse and its parsing; the
/// dictionary form with Strong's entry; the fuller lexicon (Abbott-Smith for
/// Greek, Brown-Driver-Briggs for Hebrew); how the BSB translates it; and
/// every place it appears.
///
/// Every line is quoted from published reference works through
/// Words.sqlite. Nothing on the card is generated.
struct WordCard: View {
    let word: InterlinearWord
    let onOpenVerse: (VerseID) -> Void

    @Environment(AppModel.self) private var model
    @State private var entry: LexiconEntry?
    @State private var occurrences: [WordOccurrence] = []
    @State private var texts: [VerseID: String] = [:]
    @State private var showing = 25

    private var form: WordForm? { word.form }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                if let form { parsing(form) }
                if let entry { dictionaryForm(entry) }
                if !occurrences.isEmpty { translations }
                if let entry { strongs(entry) }
                if let entry, !entry.entry.isEmpty { lexicon(entry) }
                if !occurrences.isEmpty { concordance }
                footer
            }
            .padding(.horizontal, 26)
            .padding(.top, 30)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .tint(Zoe.peach)
        .environment(\.openURL, OpenURLAction { url in
            if let verse = VerseID(link: url) {
                onOpenVerse(verse)
                return .handled
            }
            return .systemAction
        })
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground { ZoeAtmosphere(glow: 0.25) }
        .task { await load() }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let form {
                Text(form.strongs.isEmpty ? form.language.name : "\(form.language.name) · Strong's \(form.strongsNumber)")
                    .zoeLabelStyle(Zoe.peach)
                Text(form.original)
                    .font(.system(size: 46, design: .serif))
                    .foregroundStyle(Zoe.ink)
                    .frame(maxWidth: .infinity, alignment: form.language.readsRightToLeft ? .trailing : .leading)
                if !form.transliteration.isEmpty {
                    Text(form.transliteration).font(.zoeSerif(.title3).italic()).foregroundStyle(Zoe.ink.opacity(0.85))
                }
            }
            Text(word.isTranslated
                 ? "\u{201C}\(word.english)\u{201D} in \(model.bible.label(for: word.verse))"
                 : "Left untranslated in \(model.bible.label(for: word.verse))")
                .font(.zoeSerif(.body).italic())
                .foregroundStyle(Zoe.inkMuted)
            if !word.footnote.isEmpty {
                Text("BSB footnote: \(word.footnote)")
                    .font(.zoeSerif(.footnote))
                    .foregroundStyle(Zoe.inkMuted)
            }
        }
    }

    private func parsing(_ form: WordForm) -> some View {
        section("In this verse") {
            VStack(alignment: .leading, spacing: 4) {
                Text(form.parsing).font(.zoeSerif(.body)).foregroundStyle(Zoe.ink)
                Text(form.parseCode).font(.zoeSerif(.footnote)).foregroundStyle(Zoe.inkMuted)
            }
        }
    }

    private func dictionaryForm(_ entry: LexiconEntry) -> some View {
        section("The word") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(entry.lemma).font(.system(size: 30, design: .serif)).foregroundStyle(Zoe.peach)
                    Text(entry.transliteration).font(.zoeSerif(.title3).italic())
                }
                fact("Part of speech", entry.partOfSpeech)
                fact("Short definition", entry.gloss)
                fact("Phonetic spelling", entry.pronunciation)
                fact("Occurs", usageSummary)
            }
        }
    }

    private var translations: some View {
        section("How the BSB translates it") {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(renderings.prefix(14), id: \.text) { rendering in
                    HStack(spacing: 5) {
                        Text(rendering.text).font(.zoeSerif(.subheadline))
                        Text("\(rendering.count)").font(.zoeSerif(.caption)).foregroundStyle(Zoe.inkMuted)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.07), in: Capsule())
                }
            }
        }
    }

    private func strongs(_ entry: LexiconEntry) -> some View {
        section("Strong's Exhaustive Concordance") {
            VStack(alignment: .leading, spacing: 10) {
                if !entry.definition.isEmpty { prose(entry.definition) }
                if !entry.derivation.isEmpty { fact("Derivation", entry.derivation) }
                if !entry.kjvUsage.isEmpty { fact("KJV", entry.kjvUsage) }
            }
        }
    }

    private func lexicon(_ entry: LexiconEntry) -> some View {
        section(entry.entrySource) {
            Text(Self.markdown(entry.entry))
                .font(.zoeSerif(.body))
                .foregroundStyle(Zoe.ink.opacity(0.92))
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var concordance: some View {
        section("Every place it appears · \(occurrences.count)") {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(occurrences.prefix(showing)) { occurrence in
                    Button { onOpenVerse(occurrence.verse) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.bible.label(for: occurrence.verse))
                                .font(.zoeSerif(.subheadline, weight: .semibold))
                                .foregroundStyle(occurrence.verse == word.verse ? Zoe.ink : Zoe.peach)
                            if let text = texts[occurrence.verse] {
                                Text(Self.marking(occurrence.english, in: text))
                                    .font(.zoeSerif(.subheadline))
                                    .foregroundStyle(Zoe.ink.opacity(0.8))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if occurrences.count > showing {
                    Button("Show \(min(100, occurrences.count - showing)) more") {
                        showing += 100
                        Task { await loadTexts() }
                    }
                    .font(.zoeSerif(.subheadline))
                    .foregroundStyle(Zoe.peach)
                }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let form, !form.strongs.isEmpty,
               let url = URL(string: "https://biblehub.com/\(form.language == .greek ? "greek" : "hebrew")/\(form.strongsNumber).htm") {
                Link(destination: url) {
                    Label("See this word on Bible Hub", systemImage: "arrow.up.right.square")
                        .font(.zoeSerif(.subheadline))
                }
                .foregroundStyle(Zoe.peach)
            }
            Text(Self.markdown(credits))
                .font(.zoeSerif(.caption))
                .foregroundStyle(Zoe.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Pieces

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).zoeLabelStyle()
            content()
        }
    }

    @ViewBuilder private func fact(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            Text("\(Text(label).foregroundStyle(Zoe.inkMuted))  \(Text(value).foregroundStyle(Zoe.ink))")
                .font(.zoeSerif(.subheadline))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func prose(_ text: String) -> some View {
        Text(text)
            .font(.zoeSerif(.body))
            .foregroundStyle(Zoe.ink.opacity(0.92))
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var usageSummary: String {
        guard !occurrences.isEmpty else { return "" }
        let verses = Set(occurrences.map(\.verse)).count
        let times = occurrences.count == 1 ? "once" : "\(occurrences.count) times"
        return verses == occurrences.count ? times : "\(times) in \(verses) verses"
    }

    private var credits: String {
        let interlinear = "Word, parsing and translation from the Berean Interlinear Bible (public domain). Strong's Exhaustive Concordance, James Strong, 1890 (public domain)."
        switch form?.language {
        case .greek:
            return interlinear + " Abbott-Smith, *A Manual Greek Lexicon of the New Testament*, as edited by STEPBible.org from work at Tyndale House, Cambridge (CC BY 4.0, [STEPBible-Data](https://STEPBible.github.io/STEPBible-Data)); reformatted for display."
        case .hebrew, .aramaic:
            return interlinear + " Brown-Driver-Briggs (outline) and Strong's Hebrew dictionary from the Open Scriptures Hebrew Bible Project (CC BY 4.0); reformatted for display."
        case nil:
            return interlinear
        }
    }

    // MARK: - Data

    /// The BSB's renderings, most used first, case variants merged ("Blessed"
    /// and "blessed"); supplied-word brackets set aside.
    private struct Rendering { let text: String; let count: Int }

    private var renderings: [Rendering] {
        var counts: [String: (text: String, count: Int)] = [:]
        for occurrence in occurrences where occurrence.english != "-" && occurrence.english != "…" {
            let text = occurrence.english.replacingOccurrences(of: "[\\[\\]{}]", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            let key = text.lowercased()
            let current = counts[key]
            counts[key] = (current?.text ?? text, (current?.count ?? 0) + 1)
        }
        return counts.values.map { Rendering(text: $0.text, count: $0.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.text < $1.text }
    }

    private func load() async {
        guard let form, !form.strongs.isEmpty else { return }
        entry = try? await model.bible.lexicon(form.strongs)
        var found = (try? await model.bible.occurrences(of: form.strongs)) ?? []
        // Begin with this verse, then the rest in canonical order.
        if let here = found.firstIndex(where: { $0.verse == word.verse }) { found.insert(found.remove(at: here), at: 0) }
        occurrences = found
        await loadTexts()
    }

    private func loadTexts() async {
        let needed = Array(Set(occurrences.prefix(showing).map(\.verse)).filter { texts[$0] == nil })
        guard !needed.isEmpty, let found = try? await model.bible.text(of: needed) else { return }
        texts.merge(found) { current, _ in current }
    }

    /// Inline Markdown, keeping line breaks (lexicon entries use them for senses).
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }

    /// The verse with this word's English marked, where it can be found.
    static func marking(_ english: String, in verse: String) -> AttributedString {
        var text = AttributedString(verse)
        let plain = english.replacingOccurrences(of: "[\\[\\]{}]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !plain.isEmpty, plain != "-", plain != "…",
              let range = text.range(of: plain, options: [.caseInsensitive, .diacriticInsensitive]) else { return text }
        text[range].foregroundColor = Zoe.peach
        text[range].font = .zoeSerif(.subheadline, weight: .semibold)
        return text
    }
}
