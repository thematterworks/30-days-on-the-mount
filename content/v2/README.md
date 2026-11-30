# 30 Days on the Mount: 2.0 content

All of the written content for 2.0, and none of the code. Everything here is **additive**. The 31 days,
their titles, scriptures, practices and morning stories stay as they are. This folder adds three new
things:

1. **Weekly Lessons** (`lessons/`): five sessions, one opening each week. A lesson opens the week's
   substantial inquiry, the ideas, the frameworks and the words, and is written to be read alone or used
   as a group's weekly gathering. Each has slots for a video and a podcast episode, with a brief for each.
2. **Midday: Go deeper** (`days/`): a short article for each day (about a three-minute read). It opens
   the morning practice's word and world, with a slot for a video that will later sit beside or replace
   the article. The midday notification opens it.
3. **Evening: Close the day** (`days/`): an accounting page for each day. The evening notification opens
   it, and it completes the day. It follows the method: action, the wall, a gentle "what stopped you?",
   naming it, tasting by contrast, and choice.

## The shape of a day in 2.0

| Moment | Notification | Opens | What it is |
|---|---|---|---|
| Morning | (as now) | The guided story (as now) | The invitation: threshold, hook, scripture, teaching, practice, surrender |
| Midday | `midday.push` | **Go deeper** | A short article (and later a video) on the day's word and world, ending with one question to carry |
| Evening | `evening.push` | **Close the day** | Did you walk it? What stopped you? Name it. Where did you taste the other world? A closing word |

The midday and evening pieces unlock as the day goes on. They are always reachable from the day itself,
so someone who misses a notification loses nothing.

## The shape of a week

| Week | Lesson (opens the week) | Days | The sermon | The movement |
|---|---|---|---|---|
| 1 | The Good Life | 1–7 | Matt 4:17; 5:1–12 | Two worlds |
| 2 | The Courtroom | 8–14 | Matt 5:17–6:4 | The world we're in |
| 3 | Treasure | 15–21 | Matt 6:5–34; 11:28 | The heart |
| 4 | The Narrow Way | 22–28 | Matt 7:1–23; 11:29 | Two ways |
| 5 | Build | 29–31 | Matt 7:24–29; 2 Cor 5:17 | The life and the choice |

A lesson unlocks the morning its week begins (Day 1, 8, 15, 22, 29) and sits ahead of that day's
invitation. It stays open for the rest of the journey.

## Fields (for when we build it)

These map onto what exists today without changing it:

- **Lessons**: `week`, `title`, `subtitle`, `opensOnDay`, `days`, `scripture`, `thresholdTitle`,
  `thresholdLine`, then an ordered list of **cards** (`kind`: question, story, scripture, word, teaching,
  pairs, consider, week, together, prayer), plus `videoURL`, `podcastURL` and the media briefs. The cards
  render in the guided story's style.
- **Days**: two new groups alongside the existing `JourneyDay`:
  - `midday`: `push`, `title`, `readMinutes`, `body` (paragraphs), `carry` (one question), `videoURL`
    (null for now), `videoBrief`.
  - `evening`: `push`, `walked` (the day's version of "did you walk it?"), `wall` (the "what stopped
    you?" prompt), `names` (four tappable answers plus "something else"), `taste` (the contrast
    prompt), `closing` (a closing word).
  - `midday.push` replaces `curriculum_days.midday_push_text`, and `evening.push` replaces
    `evening_prompt_text`. Those are content changes, not structural ones.

## Voice notes (from the framework)

- Publicly a Bible study, in experience a journey, each day an invitation. Never "challenge" or "program."
- "Nothing wrong here." No one is made wrong, including the reader on a day they didn't walk it.
- Bios and Zoe are always paired with plain English: the life we protect, and the life God gives.
- Greek words are taught as words that open worlds, accurately and in context.
- The study never asks whether you need to be a Christian. It's taste and see (Psalm 34:8).
- Found in the text, not imposed on it: a way of reading, not a rule.
- Where the author's own stories belong, the text marks them `[Author's story: …]` to be told in your words.
