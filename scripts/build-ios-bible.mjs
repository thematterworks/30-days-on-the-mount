// Builds ios/Mount/Resources/BSB.sqlite — the Berean Standard Bible, bundled
// with the app so reading and search work instantly and offline.
//
// SOURCE: the plain-text BSB from bereanbible.com (https://bereanbible.com/bsb.txt),
// dedicated to the public domain. One verse per line, tab-separated:
//   Genesis 1:1<TAB>In the beginning God created the heavens and the earth.
// after a short header. The text is the finished reading edition: quotation
// marks, punctuation and supplied words exactly as printed.
//
// (The first build reconstructed verses from the interlinear "translation
// tables" workbook. That left dot-leaders ("how... can it be"), {braced}
// supplied words and dropped closing quotes ("‘Yes be ‘Yes") in about a third
// of all verses. The reading edition has none of that.)
//
// OUTPUT schema (unchanged, so highlights and verse IDs carry over):
//   books(id, name, testament, chapters)
//   verses(rowid, book, chapter, verse, text)   unique (book, chapter, verse)
//   verses_fts — FTS5 over verses.text, for instant search
//
// Verses the BSB leaves blank (Matthew 17:21 and the like, kept only as
// footnotes in print) are skipped, as before.
//
// Usage:
//   curl -L -o ~/Downloads/bsb.txt https://bereanbible.com/bsb.txt
//   node scripts/build-ios-bible.mjs ~/Downloads/bsb.txt

import { readFileSync, rmSync, statSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const rootDir = join(dirname(fileURLToPath(import.meta.url)), "..");
const input = process.argv[2];
if (!input) {
  console.error("Usage: node scripts/build-ios-bible.mjs <path/to/bsb.txt>");
  process.exit(1);
}
const output = join(rootDir, "ios/Mount/Resources/BSB.sqlite");

// Canonical Protestant order; ids match the verse IDs already stored on phones.
const BOOKS = [
  "Genesis", "Exodus", "Leviticus", "Numbers", "Deuteronomy", "Joshua", "Judges", "Ruth",
  "1 Samuel", "2 Samuel", "1 Kings", "2 Kings", "1 Chronicles", "2 Chronicles", "Ezra",
  "Nehemiah", "Esther", "Job", "Psalms", "Proverbs", "Ecclesiastes", "Song of Solomon",
  "Isaiah", "Jeremiah", "Lamentations", "Ezekiel", "Daniel", "Hosea", "Joel", "Amos",
  "Obadiah", "Jonah", "Micah", "Nahum", "Habakkuk", "Zephaniah", "Haggai", "Zechariah",
  "Malachi", "Matthew", "Mark", "Luke", "John", "Acts", "Romans", "1 Corinthians",
  "2 Corinthians", "Galatians", "Ephesians", "Philippians", "Colossians", "1 Thessalonians",
  "2 Thessalonians", "1 Timothy", "2 Timothy", "Titus", "Philemon", "Hebrews", "James",
  "1 Peter", "2 Peter", "1 John", "2 John", "3 John", "Jude", "Revelation",
];
const BOOK_ID = new Map(BOOKS.map((name, index) => [name, index + 1]));
const BOOK_ALIASES = { "Psalm": "Psalms", "Song of Songs": "Song of Solomon", "Canticles": "Song of Solomon" };

const REF_RE = /^(.+?)\s+(\d+):(\d+)$/;

console.log(`Reading ${input} (${(statSync(input).size / 1e6).toFixed(1)} MB)…`);
const lines = readFileSync(input, "utf8").replace(/^﻿/, "").split(/\r?\n/);

const verses = [];
const seen = new Set();
const unmappedBooks = new Set();
let started = false;
let unparsed = 0;
let blank = 0;
for (const line of lines) {
  if (!started) {
    // The header ends at the column titles: "Verse<TAB>Berean Standard Bible".
    if (/^Verse\t/.test(line)) started = true;
    continue;
  }
  if (!line.trim()) continue;
  const tab = line.indexOf("\t");
  const match = tab === -1 ? null : REF_RE.exec(line.slice(0, tab).trim());
  if (!match) { unparsed++; continue; }
  const name = BOOK_ALIASES[match[1]] ?? match[1];
  const book = BOOK_ID.get(name);
  if (!book) { unmappedBooks.add(match[1]); continue; }
  const chapter = Number(match[2]);
  const verse = Number(match[3]);
  const text = line.slice(tab + 1).replace(/\s+/g, " ").trim();
  if (!text) { blank++; continue; }
  const key = `${book}:${chapter}:${verse}`;
  if (seen.has(key)) throw new Error(`Duplicate verse ${match[0]}`);
  seen.add(key);
  verses.push({ book, chapter, verse, text });
}
if (!started) throw new Error("No \"Verse<TAB>…\" header line found; is this bsb.txt?");

// Build the database.
rmSync(output, { force: true });
const db = new DatabaseSync(output);
db.exec(`
  PRAGMA journal_mode = OFF;
  PRAGMA page_size = 4096;
  CREATE TABLE books (id INTEGER PRIMARY KEY, name TEXT NOT NULL, testament TEXT NOT NULL, chapters INTEGER NOT NULL);
  CREATE TABLE verses (book INTEGER NOT NULL, chapter INTEGER NOT NULL, verse INTEGER NOT NULL, text TEXT NOT NULL);
  CREATE UNIQUE INDEX verses_ref ON verses (book, chapter, verse);
  CREATE VIRTUAL TABLE verses_fts USING fts5 (text, content = 'verses', content_rowid = 'rowid', tokenize = 'porter unicode61');
`);

const insertVerse = db.prepare("INSERT INTO verses (book, chapter, verse, text) VALUES (?, ?, ?, ?)");
const chapters = new Map();
db.exec("BEGIN");
for (const v of verses.sort((a, b) => a.book - b.book || a.chapter - b.chapter || a.verse - b.verse)) {
  insertVerse.run(v.book, v.chapter, v.verse, v.text);
  chapters.set(v.book, Math.max(chapters.get(v.book) ?? 0, v.chapter));
}
const insertBook = db.prepare("INSERT INTO books (id, name, testament, chapters) VALUES (?, ?, ?, ?)");
BOOKS.forEach((name, i) => insertBook.run(i + 1, name, i < 39 ? "OT" : "NT", chapters.get(i + 1) ?? 0));
db.exec("COMMIT");
db.exec("INSERT INTO verses_fts (verses_fts) VALUES ('rebuild'); INSERT INTO verses_fts (verses_fts) VALUES ('optimize'); VACUUM;");

// Report, with spot checks a reader would notice immediately.
const count = db.prepare("SELECT COUNT(*) AS n FROM verses").get().n;
const verse = (book, chapter, number) =>
  db.prepare("SELECT text FROM verses WHERE book = ? AND chapter = ? AND verse = ?").get(BOOK_ID.get(book), chapter, number)?.text;
console.log(`\nWrote ${output} (${(statSync(output).size / 1e6).toFixed(1)} MB)`);
console.log(`  ${count.toLocaleString()} verses in ${BOOKS.length} books; ${blank} blank in the BSB (skipped); ${unparsed} unparsed lines; unmapped books: ${[...unmappedBooks].join(", ") || "none"}`);
console.log(`  Genesis 1:1  — ${verse("Genesis", 1, 1)}`);
console.log(`  Matthew 5:3  — ${verse("Matthew", 5, 3)}`);
console.log(`  Matthew 5:37 — ${verse("Matthew", 5, 37)}`);
console.log(`  John 3:16    — ${verse("John", 3, 16)}`);
console.log(`  Galatians 5:23 — ${verse("Galatians", 5, 23)}`);
const leftovers = db.prepare(`SELECT COUNT(*) AS n FROM verses WHERE text LIKE '%{%' OR text LIKE '%[%' OR text LIKE '%vvv%' OR text LIKE '% - %'`).get().n;
const ellipses = db.prepare(`SELECT COUNT(*) AS n FROM verses WHERE text LIKE '%...%' OR text LIKE '%…%'`).get().n;
console.log(`  verses carrying markers: ${leftovers}; with ellipses (the BSB has a handful of real ones): ${ellipses}`);
const hits = db.prepare("SELECT COUNT(*) AS n FROM verses_fts WHERE verses_fts MATCH 'blessed'").get().n;
console.log(`  FTS "blessed": ${hits} verses`);
db.close();
