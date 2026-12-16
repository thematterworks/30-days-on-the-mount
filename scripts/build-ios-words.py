#!/usr/bin/env python3
"""
Builds ios/Mount/Resources/Words.sqlite: the word-by-word layer under the
bundled Berean Standard Bible, for the Study screen's word cards.

The facts on a word card come from published reference works, never from AI:

  INTERLINEAR  Berean Bible translation tables (bsb_tables.tsv,
               https://bereanbible.com/bsb_tables.tsv). The Berean interlinear
               that Bible Hub shows: every Hebrew, Aramaic and Greek word in
               the BSB's base text with its transliteration, parsing, Strong's
               number and the English the BSB gives it, in both the original
               order and the English order. Public domain (CC0, "all download
               files are now Public Domain", berean.bible/terms.htm, 12-1-26).

  STRONG'S     Greek: Strong's Greek Dictionary in XML, Ulrik Petersen's 2007
               edition (openscriptures/strongs, StrongsGreekDictionaryXML_1.4)
               - "Public Domain -- Copy Freely".
               Hebrew: HebrewStrong.xml from the Open Scriptures Hebrew Bible
               Project (openscriptures/HebrewLexicon). Strong's text public
               domain; the XML is CC BY 4.0, credit Open Scriptures.

  LEXICONS     Greek: Abbott-Smith, Manual Greek Lexicon of the New Testament,
               as edited in STEPBible's TBESG (Translators Brief lexicon of
               Extended Strongs for Greek). Data created by STEPBible.org based
               on work at Tyndale House Cambridge, CC BY 4.0; source
               STEPBible.github.io/STEPBible-Data.
               Hebrew: Brown-Driver-Briggs, as outlined in the Open Scriptures
               BrownDriverBriggs.xml, joined to Strong's through its
               LexicalIndex.xml. CC BY 4.0, credit Open Scriptures.

  Changes we make to the data (STEPBible asks that changes be noted): markup
  is converted for display (HTML/XML tags to plain text with bold, italic and
  verse links); nothing in the wording of any entry is altered.

OUTPUT
  parses(id, code, description)
        each distinct parsing once: "V-PIA-3S" / "Verb - Present Indicative
        Active - 3rd Person Singular"
  forms(id, lang, original, translit, parse, strongs)
        one row per distinct word form; lang is H (Hebrew), A (Aramaic) or G
  tokens(verse, bsb, orig, form, english, before, after, footnote)
        one row per word of every verse; verse is BBCCCVVV (the app's VerseID
        code), bsb is the English (BSB) order, orig the original order.
        english is the BSB's words for it ("Blessed [are]"); "-" when the BSB
        leaves the word untranslated, "…" when its sense is carried by a
        neighbouring word.
  lexicon(strongs, lemma, translit, pron, pos, gloss, derivation, definition,
          kjv, entry, entry_source)
        strongs is "G3107" / "H3680". entry is the Abbott-Smith or BDB text in
        inline Markdown; verse references are links of the form
        mount-verse:40005003.

SOURCES (download each into its own folder; they are data, never run)
  https://bereanbible.com/bsb_tables.tsv
  https://raw.githubusercontent.com/openscriptures/strongs/master/greek/StrongsGreekDictionaryXML_1.4.zip
      (unzip; the dictionary is strongsgreek.xml)
  https://raw.githubusercontent.com/openscriptures/HebrewLexicon/master/HebrewStrong.xml
  https://raw.githubusercontent.com/openscriptures/HebrewLexicon/master/BrownDriverBriggs.xml
  https://raw.githubusercontent.com/openscriptures/HebrewLexicon/master/LexicalIndex.xml
  https://raw.githubusercontent.com/STEPBible/STEPBible-Data/master/Lexicons/TBESG%20-%20Translators%20Brief%20lexicon%20of%20Extended%20Strongs%20for%20Greek%20-%20STEPBible.org%20CC%20BY.txt

  The build checks itself: the English rebuilt from the words must match
  BSB.sqlite verse for verse (the Dec 2026 tables differ only at Exodus 38:28
  and Judges 16:14, where bsb.txt carries a newer wording), and every Strong's
  number used must have a lexicon entry. Occurrence counts match Bible Hub's
  Englishman's Concordance (G3107 50, H3680 152, H3847 110, G3340 34, G3408 29).

USAGE
  python3 -I scripts/build-ios-words.py \
    --tables      <dir>/bsb_tables.tsv \
    --greek       <dir>/strongsgreek.xml \
    --hebrew      <dir>/HebrewStrong.xml \
    --bdb         <dir>/BrownDriverBriggs.xml \
    --index       <dir>/LexicalIndex.xml \
    --tbesg       <dir>/TBESG.txt \
    --bible       ios/Mount/Resources/BSB.sqlite \
    --out         ios/Mount/Resources/Words.sqlite
"""

import argparse
import html
import os
import re
import sqlite3
import sys
import xml.etree.ElementTree as ET

# ── Books ────────────────────────────────────────────────────────────────────

# STEPBible / OSIS-style abbreviations used in Abbott-Smith references → our
# book ids (1–66). Apocrypha (Sir, Wis, 1Ma…) are left unlinked.
STEP_BOOKS = {
    "Gen": 1, "Exo": 2, "Lev": 3, "Num": 4, "Deu": 5, "Jos": 6, "Jdg": 7, "Rut": 8,
    "1Sa": 9, "2Sa": 10, "1Ki": 11, "2Ki": 12, "1Ch": 13, "2Ch": 14, "Ezr": 15,
    "Neh": 16, "Est": 17, "Job": 18, "Psa": 19, "Pss": 19, "PSS": 19, "Pro": 20,
    "Ecc": 21, "Sng": 22, "Isa": 23, "Jer": 24, "Lam": 25, "Ezk": 26, "Dan": 27,
    "Hos": 28, "Jol": 29, "Amo": 30, "Oba": 31, "Jon": 32, "Mic": 33, "Nam": 34,
    "Hab": 35, "Zep": 36, "Hag": 37, "Zec": 38, "Mal": 39,
    "Mat": 40, "Matt": 40, "Mrk": 41, "Mark": 41, "Luk": 42, "Luke": 42,
    "Jhn": 43, "John": 43, "Act": 44, "Acts": 44, "Rom": 45, "1Co": 46, "1Cor": 46,
    "2Co": 47, "Gal": 48, "Eph": 49, "Php": 50, "Phil": 50, "Col": 51, "1Th": 52,
    "2Th": 53, "1Ti": 54, "1Tim": 54, "2Ti": 55, "Tit": 56, "Phm": 57, "Heb": 58,
    "Jas": 59, "1Pe": 60, "1Pet": 60, "2Pe": 61, "1Jn": 62, "1Jo": 62, "2Jn": 63,
    "3Jn": 64, "Jud": 65, "Jude": 65, "Rev": 66,
}

GREEK_POS = {
    "A": "Adjective", "N": "Noun", "N-M": "Noun, masculine", "N-F": "Noun, feminine",
    "N-N": "Noun, neuter", "N-PRI": "Proper noun", "N-M-P": "Proper noun, masculine",
    "N-M-L": "Proper noun, place", "N-F-P": "Proper noun, feminine", "N-F-L": "Proper noun, place",
    "N-N-L": "Proper noun, place", "N-M-T": "Proper noun, title", "V": "Verb",
    "ADV": "Adverb", "CONJ": "Conjunction", "PREP": "Preposition", "PRT": "Particle",
    "PRT-N": "Particle, negative", "PRT-I": "Particle, interrogative", "INJ": "Interjection",
    "P": "Personal pronoun", "R": "Relative pronoun", "D": "Demonstrative pronoun",
    "I": "Interrogative pronoun", "X": "Indefinite pronoun", "F": "Reflexive pronoun",
    "C": "Reciprocal pronoun", "K": "Correlative pronoun", "S": "Possessive pronoun",
    "Q": "Correlative pronoun", "T": "Article", "HEB": "Hebrew word", "ARAM": "Aramaic word",
    "COND": "Conditional particle",
}

HEBREW_POS = {
    "n-m": "Noun, masculine", "n-f": "Noun, feminine", "n": "Noun", "v": "Verb",
    "a": "Adjective", "a-m": "Adjective, masculine", "a-f": "Adjective, feminine",
    "adv": "Adverb", "conj": "Conjunction", "prep": "Preposition", "inj": "Interjection",
    "n-pr-m": "Proper noun, masculine", "n-pr-f": "Proper noun, feminine",
    "n-pr-loc": "Proper noun, place", "n-pr": "Proper noun", "pron": "Pronoun",
    "pron-p": "Personal pronoun", "pron-d": "Demonstrative pronoun", "pron-r": "Relative pronoun",
    "pron-i": "Interrogative pronoun", "prt": "Particle", "x": "Particle", "d": "Pronoun",
}

# ── Markdown helpers ─────────────────────────────────────────────────────────

MD_SPECIAL = re.compile(r"([\\*_\[\]`])")


def md_escape(text):
    return MD_SPECIAL.sub(r"\\\1", text)


def emit_runs(runs):
    """Runs of (text, bold, italic, link) → inline Markdown. Whitespace is kept
    outside emphasis markers so CommonMark closes them correctly."""
    merged = []
    for run in runs:
        if not run[0]:
            continue
        if merged and merged[-1][1:] == run[1:]:
            merged[-1] = (merged[-1][0] + run[0],) + run[1:]
        else:
            merged.append(run)
    out = []
    for text, bold, italic, link in merged:
        lead = text[: len(text) - len(text.lstrip(" "))]
        trail = text[len(text.rstrip(" ")):]
        core = text.strip(" ")
        if not core:
            out.append(text)
            continue
        piece = md_escape(core)
        if link:
            piece = f"[{piece}]({link})"
        if italic:
            piece = f"*{piece}*"
        if bold:
            piece = f"**{piece}**"
        out.append(lead + piece + trail)
    return "".join(out)


def verse_link(book, chapter, verse):
    return f"mount-verse:{book * 1_000_000 + chapter * 1_000 + verse}"


def step_ref_link(target):
    """'Mat.5.3' / '1Ti.1.11; 6.15' / 'Rom.4.7-8' → link to the first verse."""
    m = re.match(r"\s*([1-3]?[A-Za-z]+)\.(\d+)\.(\d+)", target)
    if not m or m.group(1) not in STEP_BOOKS:
        return None
    return verse_link(STEP_BOOKS[m.group(1)], int(m.group(2)), int(m.group(3)))


def abbott_smith_markdown(raw):
    """TBESG definition HTML → inline Markdown."""
    runs = []
    bold = italic = False
    link = None
    for part in re.split(r"(<[^>]*>)", raw):
        if not part:
            continue
        if part.startswith("<"):
            tag = part.strip("<>/ ").split()[0].split("=")[0].lower() if part.strip("<>/ ") else ""
            closing = part.startswith("</")
            if tag in ("br", "lb"):
                runs.append(("\n", False, False, None))
            elif tag == "b":
                bold = not closing
            elif tag == "i":
                italic = not closing
            elif tag == "ref":
                if closing:
                    link = None
                else:
                    m = re.match(r"<ref\s*=\s*'([^']*)'", part)
                    link = step_ref_link(m.group(1)) if m else None
            # every other tag (re, author, date, note, greek, def, corr, a) is dropped, text kept
            continue
        text = html.unescape(part).replace("\n", " ")
        runs.append((text, bold, italic, link))
    out = emit_runs(runs)
    out = re.sub(r"[ \t]*\n[ \t]*", "\n", out)
    out = re.sub(r"\n{3,}", "\n\n", out)
    return out.strip()


def plain(element):
    """All text inside an element, whitespace collapsed."""
    return re.sub(r"\s+", " ", "".join(element.itertext())).strip()


def local(tag):
    return tag.rsplit("}", 1)[-1]


# ── Strong's Greek ───────────────────────────────────────────────────────────

def strongs_greek(path):
    def text_of(el):
        if el is None:
            return ""
        parts = [el.text or ""]
        for child in el:
            name = local(child.tag)
            if name == "greek":
                parts.append(child.get("unicode", ""))
            elif name == "strongsref":
                lang = "H" if child.get("language", "").upper().startswith("HEB") else "G"
                parts.append(f"{lang}{int(child.get('strongs', '0'))}")
            elif name == "pronunciation":
                parts.append(child.get("strongs", ""))
            else:
                parts.append("".join(child.itertext()))
            parts.append(child.tail or "")
        return re.sub(r"\s+", " ", "".join(parts)).strip()

    entries = {}
    for entry in ET.parse(path).getroot().iter("entry"):
        number = int(entry.get("strongs"))
        greek = entry.find("greek")
        pron = entry.find("pronunciation")
        kjv = text_of(entry.find("kjv_def"))
        kjv = re.sub(r"^:\s*-+\s*", "", kjv)
        entries[f"G{number}"] = {
            "lemma": greek.get("unicode", "") if greek is not None else "",
            "translit": greek.get("translit", "") if greek is not None else "",
            "pron": pron.get("strongs", "") if pron is not None else "",
            "derivation": text_of(entry.find("strongs_derivation")),
            "definition": text_of(entry.find("strongs_def")),
            "kjv": kjv,
        }
    return entries


# ── Strong's Hebrew ──────────────────────────────────────────────────────────

def strongs_hebrew(path):
    def text_of(el):
        if el is None:
            return ""
        parts = [el.text or ""]
        for child in el:
            name = local(child.tag)
            if name == "w" and child.get("src"):
                parts.append(child.get("src"))
            else:
                parts.append("".join(child.itertext()))
            parts.append(child.tail or "")
        return re.sub(r"\s+", " ", "".join(parts)).strip()

    entries = {}
    for entry in ET.parse(path).getroot():
        if local(entry.tag) != "entry":
            continue
        key = entry.get("id")  # "H3680"
        w = next((c for c in entry if local(c.tag) == "w"), None)
        find = lambda name: next((c for c in entry if local(c.tag) == name), None)
        entries[key] = {
            "lemma": (w.text or "").strip() if w is not None else "",
            "translit": w.get("xlit", "") if w is not None else "",
            "pron": w.get("pron", "") if w is not None else "",
            "pos": HEBREW_POS.get(w.get("pos", ""), w.get("pos", "")) if w is not None else "",
            "derivation": text_of(find("source")),
            "definition": text_of(find("meaning")),
            "kjv": text_of(find("usage")),
        }
    return entries


# ── Brown-Driver-Briggs (outline) via the lexical index ─────────────────────

def bdb_entries(bdb_path, index_path):
    # Strong's number → [(bdb id, short def, pos)]
    by_strong = {}
    for entry in ET.parse(index_path).getroot().iter():
        if local(entry.tag) != "entry":
            continue
        pos = next((plain(c) for c in entry if local(c.tag) == "pos"), "")
        gloss = next((plain(c) for c in entry if local(c.tag) == "def"), "")
        for xref in (c for c in entry if local(c.tag) == "xref"):
            strong, bdb = xref.get("strong"), xref.get("bdb")
            if strong and bdb:
                for s in strong.split():
                    by_strong.setdefault(int(re.sub(r"\D", "", s) or 0), []).append((bdb, gloss, pos))

    bdb = {}
    for entry in ET.parse(bdb_path).getroot().iter():
        if local(entry.tag) == "entry":
            bdb[entry.get("id")] = entry

    def inline(el, runs, bold=False, italic=False):
        if el.text:
            runs.append((re.sub(r"\s+", " ", el.text), bold, italic, None))
        for child in el:
            name = local(child.tag)
            if name in ("status", "page", "sense", "stem"):
                pass  # senses and stems are laid out by outline(); the rest isn't text
            elif name == "def":
                inline(child, runs, True, italic)
            elif name in ("pos", "em", "asp"):
                inline(child, runs, bold, True)
            else:
                inline(child, runs, bold, italic)
            if child.tail and name not in ("sense", "stem"):
                runs.append((re.sub(r"\s+", " ", child.tail), bold, italic, None))

    def outline(el, depth, lines):
        for child in el:
            if local(child.tag) != "sense":
                continue
            runs = []
            stem = next((c for c in child if local(c.tag) == "stem"), None)
            if stem is not None:
                runs.append((plain(stem), True, False, None))
                if stem.tail:
                    runs.append((re.sub(r"\s+", " ", stem.tail), False, False, None))
            if child.get("n"):
                runs.insert(0, (f"{child.get('n')}. ", False, False, None))
            inline(child, runs)
            text = emit_runs(runs).strip()
            text = re.sub(r"\s+([,.;:])", r"\1", text)
            if text:
                lines.append(" " * depth + text)
            outline(child, depth + 1, lines)

    def render(entry):
        runs = []
        inline(entry, runs)
        head = re.sub(r"\s+([,.;:])", r"\1", emit_runs(runs).strip())
        lines = [head] if head else []
        outline(entry, 0, lines)
        return "\n".join(lines)

    out = {}
    for strong, refs in by_strong.items():
        texts, glosses, poses = [], [], []
        for bdb_id, gloss, pos in refs:
            if bdb_id in bdb:
                texts.append(render(bdb[bdb_id]))
            glosses.append(gloss)
            poses.append(pos)
        out[f"H{strong}"] = {
            "entry": "\n\n".join(t for t in texts if t),
            "gloss": next((g for g in glosses if g), ""),
        }
    return out


# ── Abbott-Smith (STEPBible TBESG) ──────────────────────────────────────────

def abbott_smith(path):
    out = {}
    with open(path, encoding="utf-8-sig") as f:
        for line in f:
            cols = line.rstrip("\r\n").split("\t")
            if len(cols) < 8 or not re.fullmatch(r"G\d{4}", cols[0]):
                continue
            key = f"G{int(cols[0][1:])}"
            if key in out:
                continue
            pos = cols[5].removeprefix("G:")
            out[key] = {
                "lemma": cols[3].strip(),
                "translit": cols[4].strip(),
                "pos": GREEK_POS.get(pos, pos),
                "gloss": cols[6].strip(),
                "entry": abbott_smith_markdown(cols[7]),
            }
    return out


# ── Interlinear tables ───────────────────────────────────────────────────────

def clean_english(raw):
    text = re.sub(r"<[^>]*>", " ", raw)
    text = re.sub(r"\bvvv\b", " ", text)
    text = re.sub(r"\s+", " ", text).strip()
    if text == ". . .":
        return "…"
    return text


def read_tables(path, book_ids):
    """Yields (verse_code, [token dicts in BSB order])."""
    current_ref = None
    verse_tokens = []

    def verse_code(ref):
        m = re.match(r"^(.*) (\d+):(\d+)$", ref)
        name = "Psalms" if m.group(1) == "Psalm" else m.group(1)
        return book_ids[name] * 1_000_000 + int(m.group(2)) * 1_000 + int(m.group(3))

    with open(path, encoding="utf-8-sig") as f:
        header = next(f).rstrip("\r\n").split("\t")
        assert header[0] == "Heb Sort" and header[18].strip() == "BSB version", header
        for line in f:
            c = line.rstrip("\r\n").split("\t")
            c += [""] * (23 - len(c))
            if c[12].strip():
                if current_ref is not None and verse_tokens:
                    yield verse_code(current_ref), verse_tokens
                current_ref, verse_tokens = c[12].strip(), []
            original = c[5].strip()
            english_raw = c[18].strip()
            if not original and not english_raw:
                continue  # spacer rows
            lang = {"Hebrew": "H", "Aramaic": "A", "Greek": "G"}.get(c[4])
            if lang is None:
                continue
            number = (c[10] or c[11]).strip()
            strongs = (("G" if lang == "G" else "H") + str(int(number))) if number.isdigit() else ""
            orig_sort = float(c[1] if lang == "G" else c[0])
            verse_tokens.append({
                "lang": lang,
                "original": original,
                "translit": c[7].strip(),
                "parse_code": c[8].strip(),
                "parse": c[9].strip(),
                "strongs": strongs,
                "orig_sort": orig_sort,
                "english": clean_english(english_raw) if english_raw else "-",
                "before": c[17].strip(),
                "after": (c[19] + c[20]).strip(),
                "footnote": re.sub(r"\s+", " ", re.sub(r"<[^>]*>", " ", c[21])).strip(),
            })
        if current_ref is not None and verse_tokens:
            yield verse_code(current_ref), verse_tokens


# ── Build ────────────────────────────────────────────────────────────────────

SCHEMA = """
CREATE TABLE parses(id INTEGER PRIMARY KEY, code TEXT NOT NULL, description TEXT NOT NULL);
CREATE TABLE forms(
  id INTEGER PRIMARY KEY, lang TEXT NOT NULL, original TEXT NOT NULL, translit TEXT NOT NULL,
  parse INTEGER NOT NULL REFERENCES parses(id), strongs TEXT NOT NULL
);
CREATE TABLE tokens(
  verse INTEGER NOT NULL, bsb INTEGER NOT NULL, orig INTEGER NOT NULL, form INTEGER,
  english TEXT NOT NULL, before TEXT NOT NULL, after TEXT NOT NULL, footnote TEXT NOT NULL,
  PRIMARY KEY (verse, bsb)
) WITHOUT ROWID;
CREATE TABLE lexicon(
  strongs TEXT PRIMARY KEY, lemma TEXT NOT NULL, translit TEXT NOT NULL, pron TEXT NOT NULL,
  pos TEXT NOT NULL, gloss TEXT NOT NULL, derivation TEXT NOT NULL, definition TEXT NOT NULL,
  kjv TEXT NOT NULL, entry TEXT NOT NULL, entry_source TEXT NOT NULL
);
"""


def main():
    ap = argparse.ArgumentParser()
    for name in ("tables", "greek", "hebrew", "bdb", "index", "tbesg", "bible", "out"):
        ap.add_argument(f"--{name}", required=True)
    a = ap.parse_args()

    bible = sqlite3.connect(f"file:{a.bible}?mode=ro", uri=True)
    book_ids = {name: id for id, name in bible.execute("SELECT id, name FROM books")}

    if os.path.exists(a.out):
        os.remove(a.out)
    db = sqlite3.connect(a.out)
    db.executescript(SCHEMA)

    forms = {}
    parses = {}
    token_rows = []
    verses = 0
    for code, tokens in read_tables(a.tables, book_ids):
        verses += 1
        # Carry punctuation from a word with no English of its own ("( vvv")
        # onto the next word, so the English reads as printed.
        carry = ""
        order = sorted(range(len(tokens)), key=lambda i: tokens[i]["orig_sort"])
        orig_rank = {i: rank for rank, i in enumerate(order)}
        for bsb, t in enumerate(tokens):
            english = t["english"]
            if english not in ("-", "…") and not re.search(r"[A-Za-z0-9]", english):
                carry += english
                english = "…"
            before = t["before"]
            if carry and english not in ("-", "…"):
                before, carry = carry + before, ""
            form_id = None
            if t["original"]:
                parse_id = parses.setdefault((t["parse_code"], t["parse"]), len(parses) + 1)
                key = (t["lang"], t["original"], t["translit"], parse_id, t["strongs"])
                form_id = forms.get(key)
                if form_id is None:
                    form_id = forms[key] = len(forms) + 1
            token_rows.append((code, bsb, orig_rank[bsb], form_id, english, before, t["after"], t["footnote"]))

    db.executemany("INSERT INTO parses VALUES (?,?,?)", [(i,) + k for k, i in parses.items()])
    db.executemany("INSERT INTO forms VALUES (?,?,?,?,?,?)", [(i,) + k for k, i in forms.items()])
    db.executemany("INSERT INTO tokens VALUES (?,?,?,?,?,?,?,?)", token_rows)
    db.execute("CREATE INDEX forms_strongs ON forms(strongs)")
    db.execute("CREATE INDEX tokens_form ON tokens(form)")

    # Lexicon
    greek, hebrew = strongs_greek(a.greek), strongs_hebrew(a.hebrew)
    abbott, bdb = abbott_smith(a.tbesg), bdb_entries(a.bdb, a.index)
    rows = []
    for key in sorted(set(greek) | set(abbott)):
        s, l = greek.get(key, {}), abbott.get(key, {})
        rows.append((key, s.get("lemma") or l.get("lemma", ""), l.get("translit") or s.get("translit", ""),
                     s.get("pron", ""), l.get("pos", ""), l.get("gloss", ""), s.get("derivation", ""),
                     s.get("definition", ""), s.get("kjv", ""), l.get("entry", ""),
                     "Abbott-Smith" if l.get("entry") else ""))
    for key in sorted(set(hebrew) | set(bdb)):
        s, b = hebrew.get(key, {}), bdb.get(key, {})
        rows.append((key, s.get("lemma", ""), s.get("translit", ""), s.get("pron", ""), s.get("pos", ""),
                     b.get("gloss", ""), s.get("derivation", ""), s.get("definition", ""), s.get("kjv", ""),
                     b.get("entry", ""), "Brown-Driver-Briggs" if b.get("entry") else ""))
    db.executemany("INSERT INTO lexicon VALUES (?,?,?,?,?,?,?,?,?,?,?)", rows)
    db.commit()

    # ── Checks ──
    def norm(s):
        s = s.lower().replace("’", "'").replace("‘", "'")
        s = re.sub(r"[\[\]{}]", "", s)
        s = re.sub(r"[^a-z0-9' ]+", " ", s)
        return [w.strip("'") for w in s.split() if w.strip("'")]

    english = {}
    for verse, word in db.execute("SELECT verse, english FROM tokens WHERE english NOT IN ('-', '…') ORDER BY verse, bsb"):
        english.setdefault(verse, []).append(word)
    mismatched = []
    for b, c, v, text in bible.execute("SELECT book, chapter, verse, text FROM verses"):
        code = b * 1_000_000 + c * 1_000 + v
        if norm(" ".join(english.get(code, []))) != norm(text):
            mismatched.append(code)

    used = {s for (s,) in db.execute("SELECT DISTINCT strongs FROM forms WHERE strongs != ''")}
    have = {s for (s,) in db.execute("SELECT strongs FROM lexicon")}
    print(f"verses {verses}, words {len(token_rows)}, distinct forms {len(forms)}, lexicon entries {len(rows)}")
    print(f"English rebuilt from the words matches the app's Bible in all but {len(mismatched)} verses: {mismatched}")
    print(f"Strong's numbers used {len(used)}, without a lexicon entry {len(used - have)}: {sorted(used - have)[:20]}")
    print(f"Greek entries with Abbott-Smith {sum(1 for r in rows if r[10] == 'Abbott-Smith')}, "
          f"Hebrew entries with BDB {sum(1 for r in rows if r[10] == 'Brown-Driver-Briggs')}")
    for ref, code in (("Matthew 5:3", 40005003), ("Isaiah 59:6", 23059006), ("Genesis 3:21", 1003021)):
        words = db.execute("""SELECT t.english, f.original, f.translit, p.description, f.strongs FROM tokens t
                              LEFT JOIN forms f ON f.id = t.form LEFT JOIN parses p ON p.id = f.parse
                              WHERE t.verse = ? ORDER BY t.bsb""", (code,)).fetchall()
        print(f"\n{ref}")
        for w in words:
            print("   ", " | ".join(x or "" for x in w))
    db.execute("VACUUM")
    db.close()
    print(f"\nwrote {a.out} ({os.path.getsize(a.out) / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
