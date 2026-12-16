import Foundation
import Testing
@testable import Mount

@Suite("Journey progress")
struct JourneyProgressTests {
    @Test func daysBeforeCurrentAreCompletedCurrentIsActiveLaterAreLocked() {
        let progress = JourneyProgress(currentDay: 4)
        #expect(progress.state(of: 3) == .completed)
        #expect(progress.state(of: 4) == .active)
        #expect(progress.state(of: 5) == .locked)
    }

    @Test func noSkippingAhead() {
        let progress = JourneyProgress(currentDay: 4)
        #expect(progress.canOpen(1))
        #expect(progress.canOpen(4))
        #expect(!progress.canOpen(5))
        #expect(!progress.canOpen(0), "Day 0 is the welcome and has no story")
    }

    @Test func finishingAStoryDoesNotUnlockTomorrow() {
        var progress = JourneyProgress(currentDay: 4)
        progress.finishedStories.insert(4)
        #expect(progress.hasFinishedToday)
        #expect(progress.state(of: 5) == .locked)
    }
}

@Suite("Deep links")
struct DeepLinkTests {
    @Test(arguments: [DeepLink.day(1), .day(31), .deeper(4), .reflect(6), .companion])
    func roundTrips(_ link: DeepLink) {
        #expect(DeepLink(url: link.url) == link)
    }

    @Test(arguments: ["https://evil.com/day/3", "mount://day/0", "mount://day/abc", "mount://admin", "other://companion"])
    func rejectsAnythingElse(_ raw: String) {
        #expect(DeepLink(url: URL(string: raw)!) == nil)
    }
}

@Suite("Phone numbers")
struct PhoneNumberTests {
    @Test(arguments: [
        ("(310) 902-8045", "13109028045"),
        ("310.902.8045", "13109028045"),
        ("+1 310 902 8045", "13109028045"),
        ("13109028045", "13109028045"),
        ("+44 20 7946 0958", "442079460958"),
    ])
    func canonicalizesToTheServersFormat(_ input: String, _ expected: String) {
        #expect(PhoneNumber.canonical(input) == expected)
    }

    @Test(arguments: ["", "12345", "23109028045", "442079460958", "call me"])
    func rejectsInvalidInput(_ input: String) {
        #expect(PhoneNumber.canonical(input) == nil)
    }
}

@Suite("Bundled curriculum")
struct CurriculumTests {
    @Test func containsAllThirtyOneDaysInOrderWithContent() async throws {
        let days = try await BundledCurriculumSource().loadDays()
        #expect(days.map(\.dayNumber) == Array(1...31))
        for day in days {
            #expect(!day.title.isEmpty, "Day \(day.dayNumber) title")
            #expect(!day.hookText.isEmpty, "Day \(day.dayNumber) hook")
            #expect(!day.scriptureReference.isEmpty, "Day \(day.dayNumber) reference")
            #expect(!day.scriptureText.isEmpty, "Day \(day.dayNumber) scripture")
            #expect(!day.exegesisParagraphs.isEmpty, "Day \(day.dayNumber) exegesis")
            #expect(!day.practiceTitle.isEmpty, "Day \(day.dayNumber) practice")
            #expect(day.encouragement?.isEmpty == false, "Day \(day.dayNumber) encouragement")
            #expect((day.eveningPrayer?.split(separator: "\n").count ?? 0) >= 3, "Day \(day.dayNumber) evening prayer")
        }
    }

    @Test func omitsTheTeachingScreenWhenThereIsNoVideo() async throws {
        let day = try #require(try await BundledCurriculumSource().loadDays().first)
        #expect(day.teachingVideoURL == nil)
        #expect(StoryScreen.screens(for: day) == [.hook, .scripture, .exegesis, .wordStudy, .encouragement, .surrender])
    }

    @Test func splitsTheDayIntoMorningAndEvening() async throws {
        let day = try #require(try await BundledCurriculumSource().loadDays().first)
        #expect(StoryScreen.screens(for: day, part: .evening) == [.comingBack, .reflection, .together, .eveningPrayer])
        // Revisiting, the day runs from the word study straight into the evening.
        #expect(StoryScreen.screens(for: day, part: .whole) == [.hook, .scripture, .exegesis, .wordStudy, .encouragement, .reflection, .together, .eveningPrayer])
        var quiet = day
        quiet.encouragement = nil
        #expect(!StoryScreen.screens(for: quiet).contains(.encouragement))
    }
}

@Suite("Bundled Bible")
struct BibleTests {
    @Test func hasTheWholeCanonInOrder() async throws {
        let books = try await BibleDatabase().books()
        #expect(books.count == 66)
        #expect(books.first?.name == "Genesis")
        #expect(books.last?.name == "Revelation")
        #expect(books.first { $0.name == "Psalms" }?.chapters == 150)
        #expect(books.filter { $0.testament == .new }.count == 27)
    }

    @Test func readsTheSermonCleanly() async throws {
        let verses = try await BibleDatabase().chapter(.sermonOnTheMount)
        let three = try #require(verses.first { $0.number == 3 })
        #expect(three.text.contains("Blessed are the poor in spirit, for theirs is the kingdom of heaven."))
        let thirtySeven = try #require(verses.first { $0.number == 37 })
        #expect(thirtySeven.text == "Simply let your ‘Yes’ be ‘Yes,’ and your ‘No,’ ‘No.’ Anything more comes from the evil one.")
        for verse in verses {
            #expect(!verse.text.contains("["), "Matthew 5:\(verse.number) still has an editorial bracket")
            #expect(!verse.text.contains("{"), "Matthew 5:\(verse.number) still has a braced supplied word")
            #expect(!verse.text.contains("..."), "Matthew 5:\(verse.number) still has a dot-leader")
            #expect(!verse.text.contains("<"), "Matthew 5:\(verse.number) still has markup")
            #expect(!verse.text.contains(" - "), "Matthew 5:\(verse.number) still has a placeholder dash")
            #expect(!verse.text.lowercased().contains("vvv"), "Matthew 5:\(verse.number) still has a vvv marker")
        }
    }

    @Test func noVerseCarriesSourceMarkup() async throws {
        let database = try BibleDatabase()
        for book in try await database.books() {
            for chapter in 1...book.chapters {
                for verse in try await database.chapter(ChapterRef(book: book.id, chapter: chapter)) {
                    #expect(!verse.text.contains("<") && !verse.text.contains("{") && !verse.text.contains("|"),
                            "\(book.name) \(chapter):\(verse.number) carries markup")
                }
            }
        }
    }

    @Test func searchFindsWordsByPrefixAndSurvivesPunctuation() async throws {
        let database = try BibleDatabase()
        let hits = try await database.search("blessed meek")
        #expect(hits.contains { $0.verse.book == 40 && $0.verse.chapter == 5 && $0.verse.number == 5 })
        #expect(try await database.search("bless").isEmpty == false)
        #expect(try await database.search("\"(*:)\"").isEmpty, "punctuation-only input must not throw")
    }

    @Test(arguments: [
        ("John 3:16", 43, 3, 16),
        ("jn 3", 43, 3, nil),
        ("1 cor 13", 46, 13, nil),
        ("Matthew 5:21-22", 40, 5, 21),
        ("ps 23", 19, 23, nil),
        // The curriculum's own typography: en dashes, cross-chapter ranges,
        // lists, abbreviations.
        ("Matthew 5:38–39", 40, 5, 38),
        ("Matthew 5:43—48", 40, 5, 43),
        ("Matthew 5:43–6:4", 40, 5, 43),
        ("Matthew 6:1, 3–4", 40, 6, 1),
        ("Matt. 5:3", 40, 5, 3),
        ("Psalm 139:23–24", 19, 139, 23),
    ] as [(String, Int, Int, Int?)])
    func parsesReferences(_ text: String, _ book: Int, _ chapter: Int, _ verse: Int?) async throws {
        let books = try await BibleDatabase().books()
        #expect(ScriptureReference.parse(text, books: books) == .init(book: book, chapter: chapter, verse: verse))
    }

    @Test(arguments: ["blessed are the meek", "John 99", "Hezekiah 1", "j 3"])
    func rejectsNonReferences(_ text: String) async throws {
        let books = try await BibleDatabase().books()
        #expect(ScriptureReference.parse(text, books: books) == nil)
    }

    @Test func findsAReferenceInsideOtherWords() async throws {
        let books = try await BibleDatabase().books()
        #expect(ScriptureReference.find(in: "Read Matthew 5:3 (BSB)", books: books) == .init(book: 40, chapter: 5, verse: 3))
        #expect(ScriptureReference.find(in: "1 John 4:18, NIV", books: books) == .init(book: 62, chapter: 4, verse: 18))
        #expect(ScriptureReference.find(in: "blessed are the meek", books: books) == nil)
    }
}

@Suite("Mobile API")
struct MobileAPITests {
    @Test func decodesPostgresTimestamps() throws {
        struct Stamp: Decodable { let at: Date }
        for raw in ["2026-11-24T07:52:17.774+00:00", "2026-11-24T07:52:17+00:00", "2026-11-24T07:52:17Z"] {
            let stamp = try APIClient.decoder.decode(Stamp.self, from: Data(#"{"at":"\#(raw)"}"#.utf8))
            #expect(Calendar(identifier: .gregorian).component(.year, from: stamp.at) == 2026)
        }
    }

    @Test func serverContentOverlaysButNeverBlanksADay() throws {
        let bundled = try #require(try BundledCurriculumSource().loadDaysSync().first)
        let remote = JourneyRemoteState.Day(
            dayNumber: bundled.dayNumber, title: "Edited title", hook: "", scriptureReference: "",
            scriptureText: "", scriptureAudioURL: nil, teachingVideoURL: "https://example.com/v.mp4",
            exegesis: "  ", surrender: "", eveningPrompt: "Where did you notice mercy today?",
            morningQuestion: "What would it feel like to stop defending yourself today?", thresholdTitle: "", thresholdLine: nil
        )
        let merged = bundled.overlaid(remote)
        #expect(merged.title == "Edited title")
        #expect(merged.hookText == bundled.hookText)
        #expect(merged.exegesisText == bundled.exegesisText)
        #expect(merged.encouragement == bundled.encouragement)
        #expect(merged.practiceTitle == bundled.practiceTitle)
        #expect(merged.teachingVideoURL?.absoluteString == "https://example.com/v.mp4")
        #expect(merged.morningQuestion == "What would it feel like to stop defending yourself today?")
        #expect(merged.thresholdTitle == bundled.thresholdTitle)
    }
}

private extension BundledCurriculumSource {
    func loadDaysSync() throws -> [JourneyDay] {
        let url = try #require(Bundle.main.url(forResource: "SampleCurriculum", withExtension: "json"))
        return try JSONDecoder().decode([JourneyDay].self, from: Data(contentsOf: url))
    }
}

@Suite("Widgets")
struct WidgetTimelineTests {
    @Test func lockScreenTakesTheFirstSentence() {
        let verse = JourneySnapshot.lockScreenVerse(from: "Blessed are the meek, for they will inherit the earth. Blessed are those who hunger.")
        #expect(verse == "Blessed are the meek, for they will inherit the earth.")
    }

    @Test func eveningPromptFallsBackWhenTheServerHasNone() throws {
        let bundled = try #require(try BundledCurriculumSource().loadDaysSync().first)
        #expect(bundled.eveningPrompt == nil)
    }
}

@Suite("Companion")
struct CompanionDividerTests {
    @Test func marksTheFirstMessageOfEachDay() {
        let messages = [
            CompanionMessage(author: .participant, text: "before", dayNumber: nil),
            CompanionMessage(author: .participant, text: "a", dayNumber: 1),
            CompanionMessage(author: .companion, text: "b", dayNumber: 1),
            CompanionMessage(author: .participant, text: "c", dayNumber: 3),
        ]
        let starts = messages.indices.map { CompanionView.dayBeginning(at: $0, in: messages) }
        #expect(starts == [nil, 1, nil, 3])
    }
}

@Suite("Day titles")
struct DayTitleTests {
    @Test(arguments: [
        ("Day 31: The Ongoing Zoe", "The Ongoing Zoe"),
        ("Day 4 – Hunger for Truth", "Hunger for Truth"),
        ("Poor in Spirit", "Poor in Spirit"),
        ("Day 7:", "Day 7:"),
    ])
    func serverTitlesDropTheDayNumber(raw: String, expected: String) {
        #expect(JourneyDay.bareTitle(raw) == expected)
    }
}

@Suite("Voice transcript")
struct VoiceTranscriptTests {
    @Test func deliveryCuesAreRemoved() {
        #expect(VoiceConversation.spokenText("[warmly] That is such a deep question.") == "That is such a deep question.")
        #expect(VoiceConversation.spokenText("You know [pause] it's beautiful.") == "You know it's beautiful.")
        #expect(VoiceConversation.spokenText("[softly]") == "")
    }
}
