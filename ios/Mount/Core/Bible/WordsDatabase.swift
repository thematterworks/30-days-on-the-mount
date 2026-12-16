import Foundation
import SQLite3

/// The language a word was written in.
enum OriginalLanguage: String, Sendable {
    case hebrew = "H", aramaic = "A", greek = "G"

    var name: String {
        switch self {
        case .hebrew: "Hebrew"
        case .aramaic: "Aramaic"
        case .greek: "Greek"
        }
    }

    var readsRightToLeft: Bool { self != .greek }
}

/// One Hebrew, Aramaic or Greek word as it stands in a verse.
struct WordForm: Hashable, Sendable {
    let language: OriginalLanguage
    /// The word as written in the verse, with its prefixes and endings.
    let original: String
    let transliteration: String
    /// "V-PIA-3S"
    let parseCode: String
    /// "Verb - Present Indicative Active - 3rd Person Singular"
    let parsing: String
    /// "G3107" / "H3680"; empty for the few words with no Strong's number.
    let strongs: String

    /// "3107", for display beside the language.
    var strongsNumber: String { String(strongs.dropFirst()) }
}

/// A word of a verse, in both the order the BSB gives it in English and the
/// order it was written.
struct InterlinearWord: Identifiable, Hashable, Sendable {
    let verse: VerseID
    let englishOrder: Int
    let originalOrder: Int
    /// The BSB's words for it: "Blessed [are]". Square brackets and braces mark
    /// words the translators supplied. "-" when the BSB leaves the word
    /// untranslated; "…" when a neighbouring word carries its sense.
    let english: String
    /// Punctuation printed before and after it ("“", ",").
    let before: String
    let after: String
    /// A BSB footnote attached to this word, if any.
    let footnote: String
    let form: WordForm?

    var id: String { "\(verse.code)-\(englishOrder)" }
    var isTranslated: Bool { !english.isEmpty && english != "-" && english != "…" }
}

/// A dictionary entry for one Strong's number: Strong's own entry, plus the
/// fuller lexicon (Abbott-Smith for Greek, Brown-Driver-Briggs for Hebrew).
struct LexiconEntry: Hashable, Sendable {
    let strongs: String
    let lemma: String
    let transliteration: String
    let pronunciation: String
    let partOfSpeech: String
    let gloss: String
    let derivation: String
    let definition: String
    let kjvUsage: String
    /// Inline Markdown; verse references link as `mount-verse:40005003`.
    let entry: String
    /// "Abbott-Smith" or "Brown-Driver-Briggs".
    let entrySource: String
}

/// One place a word appears.
struct WordOccurrence: Identifiable, Hashable, Sendable {
    let verse: VerseID
    let english: String
    let index: Int
    var id: Int { index }
}

/// The word-by-word layer under the bundled Bible: ios/Mount/Resources/
/// Words.sqlite, built by scripts/build-ios-words.py from the Berean
/// interlinear tables (the interlinear Bible Hub shows), Strong's, Abbott-Smith
/// and Brown-Driver-Briggs. Every fact on a word card comes from here: nothing
/// in it is generated.
///
/// Read-only and opened `immutable`, like BibleDatabase; an actor so the
/// connection is only ever used from one thread.
actor WordsDatabase {
    enum Failure: LocalizedError {
        case missing, open(String), query(String)
        var errorDescription: String? {
            switch self {
            case .missing: "The word studies are missing from this build."
            case .open(let message), .query(let message): "The word studies couldn't be read: \(message)"
            }
        }
    }

    private final class Connection: @unchecked Sendable {
        let handle: OpaquePointer
        init(_ handle: OpaquePointer) { self.handle = handle }
        deinit { sqlite3_close(handle) }
    }

    private let connection: Connection
    private var handle: OpaquePointer { connection.handle }

    init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "Words", withExtension: "sqlite") else { throw Failure.missing }
        var db: OpaquePointer?
        let uri = "file:\(url.path(percentEncoded: true))?immutable=1"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close(db)
            throw Failure.open(message)
        }
        connection = Connection(db)
    }

    /// Every word of the given verses, in English (BSB) order.
    func words(in verses: [VerseID]) throws -> [InterlinearWord] {
        guard !verses.isEmpty else { return [] }
        let codes = verses.map { String($0.code) }.joined(separator: ",")
        return try query(
            """
            SELECT t.verse, t.bsb, t.orig, t.english, t.before, t.after, t.footnote,
                   f.lang, f.original, f.translit, p.code, p.description, f.strongs
            FROM tokens t
            LEFT JOIN forms f ON f.id = t.form
            LEFT JOIN parses p ON p.id = f.parse
            WHERE t.verse IN (\(codes))
            ORDER BY t.verse, t.bsb
            """
        ) { s in
            let language = sqlite3_column_type(s, 7) == SQLITE_NULL ? nil : OriginalLanguage(rawValue: Self.string(s, 7))
            return InterlinearWord(
                verse: Self.verseID(Int(sqlite3_column_int(s, 0))),
                englishOrder: Int(sqlite3_column_int(s, 1)),
                originalOrder: Int(sqlite3_column_int(s, 2)),
                english: Self.string(s, 3),
                before: Self.string(s, 4),
                after: Self.string(s, 5),
                footnote: Self.string(s, 6),
                form: language.map {
                    WordForm(
                        language: $0,
                        original: Self.string(s, 8),
                        transliteration: Self.string(s, 9),
                        parseCode: Self.string(s, 10),
                        parsing: Self.string(s, 11),
                        strongs: Self.string(s, 12)
                    )
                }
            )
        }
    }

    func lexicon(_ strongs: String) throws -> LexiconEntry? {
        try query(
            """
            SELECT strongs, lemma, translit, pron, pos, gloss, derivation, definition, kjv, entry, entry_source
            FROM lexicon WHERE strongs = ?1
            """,
            bind: { sqlite3_bind_text($0, 1, strongs, -1, Self.transient) }
        ) { s in
            LexiconEntry(
                strongs: Self.string(s, 0), lemma: Self.string(s, 1), transliteration: Self.string(s, 2),
                pronunciation: Self.string(s, 3), partOfSpeech: Self.string(s, 4), gloss: Self.string(s, 5),
                derivation: Self.string(s, 6), definition: Self.string(s, 7), kjvUsage: Self.string(s, 8),
                entry: Self.string(s, 9), entrySource: Self.string(s, 10)
            )
        }.first
    }

    /// Every place a Strong's number appears, in canonical order: the
    /// Englishman's Concordance.
    func occurrences(of strongs: String) throws -> [WordOccurrence] {
        var index = 0
        return try query(
            """
            SELECT t.verse, t.english FROM forms f JOIN tokens t ON t.form = f.id
            WHERE f.strongs = ?1 ORDER BY t.verse, t.bsb
            """,
            bind: { sqlite3_bind_text($0, 1, strongs, -1, Self.transient) }
        ) { s in
            defer { index += 1 }
            return WordOccurrence(verse: Self.verseID(Int(sqlite3_column_int(s, 0))), english: Self.string(s, 1), index: index)
        }
    }

    // MARK: - SQLite plumbing

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func string(_ statement: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
    }

    private static func verseID(_ code: Int) -> VerseID {
        VerseID(book: code / 1_000_000, chapter: code / 1_000 % 1_000, verse: code % 1_000)
    }

    private func query<T>(
        _ sql: String,
        bind: (OpaquePointer) -> Void = { _ in },
        row: (OpaquePointer) -> T
    ) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw Failure.query(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        bind(statement)
        var results: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: results.append(row(statement))
            case SQLITE_DONE: return results
            default: throw Failure.query(String(cString: sqlite3_errmsg(handle)))
            }
        }
    }
}

extension VerseID {
    /// Reads the `mount-verse:40005003` links in lexicon entries.
    init?(link url: URL) {
        guard url.scheme == "mount-verse", let code = Int(url.absoluteString.dropFirst("mount-verse:".count)) else { return nil }
        self.init(book: code / 1_000_000, chapter: code / 1_000 % 1_000, verse: code % 1_000)
    }
}
