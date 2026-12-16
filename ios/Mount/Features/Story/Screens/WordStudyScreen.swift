import SwiftUI

/// One word from the day's passage, opened up: the Greek as the image (as
/// the welcome shows ζωή), what it meant in Jesus' world, and a way into
/// the full word study — every occurrence, the lexicons — behind one tap.
///
/// The words live in DayWords.json, one per day. The Greek itself always
/// comes from the interlinear (Words.sqlite), so it's exactly the form in
/// the verse.
struct WordStudyScreen: View {
    let day: JourneyDay
    let isActive: Bool

    @Environment(AppModel.self) private var model
    @State private var word: InterlinearWord?
    @State private var isStudying = false

    var body: some View {
        if let study = DayWord.for(day.dayNumber) {
            VStack(spacing: 16) {
                Text("Word study").zoeLabelStyle(Zoe.peach)
                    .arrival(isActive, order: 0)
                VStack(spacing: 6) {
                    Text(word?.form?.original ?? " ")
                        .font(.zoeDisplay(50))
                        .foregroundStyle(Zoe.peach.opacity(0.92))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text("\(word?.form?.transliteration ?? "") · \(study.reference)")
                        .font(.zoeSerif(.footnote).italic())
                        .foregroundStyle(Zoe.inkMuted)
                }
                .accessibilityElement(children: .combine)
                .arrival(isActive, order: 1)
                VStack(spacing: 10) {
                    Text(study.meaning)
                        .zoeLabelStyle()
                    Text(WordCard.markdown(study.head))
                        .font(.zoeDisplay(27))
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                }
                .arrival(isActive, order: 2)
                ForEach(Array(study.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(WordCard.markdown(paragraph))
                        .font(.system(size: 16 * model.settings.readingScale, design: .serif))
                        .foregroundStyle(Zoe.ink.opacity(0.92))
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .arrival(isActive, order: 3)
                Text("Then: \(study.then)")
                    .font(.zoeSerif(.footnote).italic())
                    .foregroundStyle(Zoe.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .arrival(isActive, order: 3)
                if word != nil {
                    Button { isStudying = true } label: {
                        Label("Study this word", systemImage: "character.book.closed")
                            .font(.zoeSerif(.callout))
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .overlay(Capsule().stroke(Zoe.peach.opacity(0.6), lineWidth: 1))
                            .foregroundStyle(Zoe.peach)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                    .arrival(isActive, order: 4)
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .task(id: day.dayNumber) { await load(study) }
            .sheet(isPresented: $isStudying) {
                if let word {
                    WordCard(word: word) { verse in
                        isStudying = false
                        model.openVerse(verse)
                    }
                }
            }
        }
    }

    private func load(_ study: DayWord) async {
        guard word == nil else { return }
        let verse = VerseID(book: study.verse / 1_000_000, chapter: study.verse / 1_000 % 1_000, verse: study.verse % 1_000)
        let words = (try? await model.bible.interlinear([verse])) ?? []
        word = words.first { $0.form?.strongs == study.strongs }
    }
}

/// The day's word: which word, in which verse, and a few lines about it.
struct DayWord: Decodable, Sendable {
    let day: Int
    /// BBCCCVVV.
    let verse: Int
    let reference: String
    /// "G4434".
    let strongs: String
    let meaning: String
    let head: String
    let body: String
    let then: String

    var paragraphs: [String] {
        body.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    static let all: [Int: DayWord] = {
        guard let url = Bundle.main.url(forResource: "DayWords", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let words = try? JSONDecoder().decode([DayWord].self, from: data)
        else { return [:] }
        return Dictionary(words.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
    }()

    static func `for`(_ day: Int) -> DayWord? { all[day] }
}
