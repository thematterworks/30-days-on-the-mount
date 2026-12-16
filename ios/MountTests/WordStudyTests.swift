import Foundation
import Testing
@testable import Mount

/// The word cards quote reference works, so these check facts against the
/// sources themselves (the counts and parsings match Bible Hub's pages).
@Suite("Word studies")
struct WordStudyTests {
    private static let matthew5_3 = VerseID(book: 40, chapter: 5, verse: 3)
    private static let isaiah59_6 = VerseID(book: 23, chapter: 59, verse: 6)

    @Test func matthew5_3WordByWord() async throws {
        let words = try await WordsDatabase().words(in: [Self.matthew5_3])
        #expect(words.filter(\.isTranslated).map(\.english) ==
                ["Blessed [are]", "the", "poor", "in", "spirit", "for", "theirs", "is", "the", "kingdom", "of", "heaven"])
        let blessed = try #require(words.first)
        #expect(blessed.form?.original == "Μακάριοι")
        #expect(blessed.form?.transliteration == "Makarioi")
        #expect(blessed.form?.strongs == "G3107")
        #expect(blessed.form?.parsing == "Adjective - Nominative Masculine Plural")
        #expect(blessed.before == "“")
    }

    @Test func isaiah59_6CoverThemselvesIsKasahHitpael() async throws {
        let words = try await WordsDatabase().words(in: [Self.isaiah59_6])
        let cover = try #require(words.first { $0.english == "cover themselves" })
        #expect(cover.form?.strongs == "H3680")
        #expect(cover.form?.original == "יִתְכַּסּ֖וּ")
        #expect(cover.form?.parseCode == "V-Hitpael-Imperf-3mp")
        #expect(cover.form?.language == .hebrew)
    }

    @Test func hebrewOriginalOrderDiffersFromEnglish() async throws {
        // Genesis 1:1: בְּרֵאשִׁית בָּרָא אֱלֹהִים, "In the beginning created God".
        let words = try await WordsDatabase().words(in: [VerseID(book: 1, chapter: 1, verse: 1)])
        let original = words.sorted { $0.originalOrder < $1.originalOrder }.prefix(3).compactMap(\.form?.strongs)
        #expect(original == ["H7225", "H1254", "H430"])
    }

    @Test(arguments: [("G3107", 50), ("H3680", 152), ("H3847", 110), ("G3340", 34), ("G3408", 29)])
    func occurrenceCountsMatchTheConcordance(strongs: String, count: Int) async throws {
        let found = try await WordsDatabase().occurrences(of: strongs)
        #expect(found.count == count)
    }

    @Test func lexiconsCarryStrongsAndTheFullerEntry() async throws {
        let db = try WordsDatabase()
        let makarios = try #require(try await db.lexicon("G3107"))
        #expect(makarios.lemma == "μακάριος")
        #expect(makarios.definition.contains("supremely blest"))
        #expect(makarios.entrySource == "Abbott-Smith")
        #expect(makarios.entry.contains("(mount-verse:40005003)"))
        let kasah = try #require(try await db.lexicon("H3680"))
        #expect(kasah.lemma == "כָּסָה")
        #expect(kasah.entrySource == "Brown-Driver-Briggs")
        #expect(kasah.entry.contains("**clothe oneself**"))
    }

    @Test func everyWordOfTheSermonHasItsDictionaryEntry() async throws {
        let db = try WordsDatabase()
        let sermon = (5...7).flatMap { chapter in (1...48).map { VerseID(book: 40, chapter: chapter, verse: $0) } }
        let words = try await db.words(in: sermon)
        #expect(words.count > 1_900)  // 1,994 Greek words in the BSB base text
        for strongs in Set(words.compactMap(\.form?.strongs)) where !strongs.isEmpty {
            #expect(try await db.lexicon(strongs) != nil, "No lexicon entry for \(strongs)")
        }
    }

    /// The English put back together from the interlinear must read as the
    /// Bible in the app does, so a tapped word is always the word on the page.
    @Test func englishMatchesTheBibleThroughTheSermon() async throws {
        let bible = try BibleDatabase()
        let db = try WordsDatabase()
        for chapter in 5...7 {
            let verses = try await bible.chapter(ChapterRef(book: 40, chapter: chapter))
            let words = try await db.words(in: verses.map(\.id))
            for verse in verses {
                let rebuilt = words.filter { $0.verse == verse.id && $0.isTranslated }.map(\.english).joined(separator: " ")
                #expect(Self.normalized(rebuilt) == Self.normalized(verse.text), "Matthew \(chapter):\(verse.number)")
            }
        }
    }

    @Test func verseLinksRoundTrip() throws {
        let id = try #require(VerseID(link: URL(string: "mount-verse:40005003")!))
        #expect(id == Self.matthew5_3)
        #expect(VerseID(link: URL(string: "https://biblehub.com")!) == nil)
    }

    private static func normalized(_ text: String) -> [String] {
        text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "[\\[\\]{}]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[^a-z0-9' ]+", with: " ", options: .regularExpression)
            .split(separator: " ")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
            .filter { !$0.isEmpty }
    }

    @Test("Every day's word study is a word in its verse")
    func dayWords() async throws {
        #expect(DayWord.all.count == 31)
        let database = try WordsDatabase()
        for day in 1...31 {
            let study = try #require(DayWord.for(day))
            let verse = VerseID(book: study.verse / 1_000_000, chapter: study.verse / 1_000 % 1_000, verse: study.verse % 1_000)
            let words = try await database.words(in: [verse])
            #expect(words.contains { $0.form?.strongs == study.strongs }, "Day \(day): \(study.strongs) not in \(study.reference)")
            #expect(try await database.lexicon(study.strongs) != nil)
            #expect(study.paragraphs.count >= 1)
        }
    }
}
