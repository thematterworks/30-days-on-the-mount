import SwiftUI
import WidgetKit

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: JourneySnapshot
    /// After the evening check-in hour the widget turns to the evening
    /// question — the nightstand view in StandBy.
    var isEvening = false
}

/// Reads the snapshot the app writes to the App Group. The app reloads the
/// timeline whenever progress changes; the scheduled refresh just after
/// local midnight is the backstop for a day that turns over while the app is
/// closed.
struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(Self.entries(at: .now, snapshot: SharedStore.loadSnapshot() ?? .placeholder)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date.now
        let entries = Self.entries(at: now, snapshot: SharedStore.loadSnapshot() ?? .placeholder)
        // Asks again after the last entry, or by tomorrow at the latest.
        let tomorrow = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400 + 300)
        let after = max(entries.last.map { $0.date.addingTimeInterval(60) } ?? tomorrow, now.addingTimeInterval(900))
        completion(Timeline(entries: entries, policy: .after(min(after, tomorrow))))
    }

    /// The day now, then — if it hasn't come yet — the same day at its
    /// evening hour, then tomorrow from the next morning: the widget turns
    /// over on its own even when the app isn't opened.
    static func entries(at now: Date, snapshot: JourneySnapshot, calendar: Calendar = .current) -> [TodayEntry] {
        let today = snapshot.current(at: now)
        var entries: [TodayEntry]
        if let hour = today.eveningHour,
           let evening = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) {
            entries = now >= evening
                ? [TodayEntry(date: now, snapshot: today, isEvening: true)]
                : [TodayEntry(date: now, snapshot: today), TodayEntry(date: evening, snapshot: today, isEvening: true)]
        } else {
            entries = [TodayEntry(date: now, snapshot: today)]
        }
        // Tomorrow, from its morning (if this snapshot hasn't already passed it).
        if let next = snapshot.following?.first, let turnsAt = snapshot.turnsAt, turnsAt > now {
            entries.removeAll { $0.date >= turnsAt }
            entries.append(TodayEntry(date: turnsAt, snapshot: next))
        }
        return entries
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: TodayProvider()) { entry in
            TodayWidgetView(snapshot: entry.snapshot, isEvening: entry.isEvening)
                .containerBackground(for: .widget) {
                    // Evening is darker and lower-glare: on a nightstand, it
                    // shouldn't light the room.
                    if entry.isEvening {
                        ZStack {
                            LinearGradient(colors: [Color(hex: 0x2C3052), Color(hex: 0x181B30)], startPoint: .top, endPoint: .bottom)
                            RadialGradient(colors: [Zoe.peach.opacity(0.10), .clear], center: .topTrailing, startRadius: 0, endRadius: 220)
                        }
                    } else {
                        Zoe.gradient
                    }
                }
                .widgetURL(entry.isEvening ? DeepLink.reflect(entry.snapshot.dayNumber).url : DeepLink.day(entry.snapshot.dayNumber).url)
        }
        .configurationDisplayName("Today on the Mount")
        .description("Your day and its practice; the evening question at night.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayWidgetView: View {
    let snapshot: JourneySnapshot
    var isEvening = false
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if isEvening, family == .systemSmall || family == .systemMedium {
            evening
        } else {
            day
        }
    }

    /// The evening question. StandBy shows small widgets on the nightstand
    /// after the check-in hour, so it stays low-glare: soft ink on deep navy,
    /// the day's name for context, and the question given room to breathe.
    @ViewBuilder
    private var evening: some View {
        if family == .systemMedium {
            HStack(alignment: .top, spacing: 18) {
                // The same left column as the day widget: where we are today.
                VStack(alignment: .leading, spacing: 6) {
                    eveningLabel("Day \(snapshot.dayNumber)")
                    Text(snapshot.title)
                        .font(.system(size: ZoeType.wordSafeSize(17, for: snapshot.title, fits: 11), weight: .semibold, design: .serif))
                        .foregroundStyle(Zoe.ink.opacity(0.92))
                        .lineLimit(3)
                        .minimumScaleFactor(0.85)
                    Image("MountainLine")
                        .resizable()
                        .renderingMode(.template)
                        .scaledToFit()
                        .frame(width: 96)
                        .foregroundStyle(Zoe.peach.opacity(0.55))
                        .widgetAccentable()
                        .accessibilityHidden(true)
                        .padding(.top, 2)
                    Spacer(minLength: 0)
                    closeTheDay
                }
                .frame(width: 112, alignment: .leading)

                eveningQuestion(size: 18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                eveningLabel("Tonight")
                Spacer(minLength: 0)
                eveningQuestion(size: 15)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func eveningLabel(_ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "moon.fill")
                .font(.system(size: 9))
            Text(text)
        }
        .zoeLabelStyle(Zoe.peach.opacity(0.85))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func eveningQuestion(size: CGFloat) -> some View {
        Text(snapshot.eveningPrompt ?? JourneySnapshot.fallbackEveningPrompt)
            .font(.system(size: size, design: .serif).italic())
            .foregroundStyle(Zoe.ink.opacity(0.9))
            .lineSpacing(3)
            .minimumScaleFactor(0.75)
            .lineLimit(5)
    }

    /// Tapping the widget opens the day's reflection, where it's closed.
    private var closeTheDay: some View {
        HStack(spacing: 4) {
            Text("Close the day")
            Image(systemName: "arrow.right")
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(Zoe.peach.opacity(0.9))
    }

    @ViewBuilder
    private var day: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(snapshot.dayNumber), in: 0...Double(max(snapshot.totalDays, 1))) {
                Text("Day")
            } currentValueLabel: {
                Text("\(snapshot.dayNumber)").font(.system(.title3, design: .serif))
            }
            .gaugeStyle(.accessoryCircularCapacity)

        case .accessoryRectangular:
            // The day's verse, read every time the phone is picked up.
            if let verse = snapshot.verse {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verse)
                        .font(.system(.footnote, design: .serif))
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                    Text(snapshot.verseReference ?? "Day \(snapshot.dayNumber)")
                        .font(.zoeLabel)
                        .textCase(.uppercase)
                        .widgetAccentable()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Day \(snapshot.dayNumber)").font(.zoeLabel).textCase(.uppercase)
                    Text(snapshot.title).font(.system(.headline, design: .serif)).lineLimit(1)
                    Text(snapshot.practiceTitle).font(.caption).lineLimit(1)
                }
            }

        case .accessoryInline:
            Text("Day \(snapshot.dayNumber) · \(snapshot.title)")

        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                header
                // A column of its own, level with the day's: a label, then
                // the hook's first sentence whole, not a paragraph cut off
                // mid-word.
                VStack(alignment: .leading, spacing: 6) {
                    Text("The invitation").zoeLabelStyle(Zoe.peach)
                    Text(Self.tidy(snapshot.hookText))
                        .font(.system(.footnote, design: .serif))
                        .foregroundStyle(Zoe.ink.opacity(0.88))
                        .lineSpacing(3)
                        .lineLimit(6)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(Zoe.ink)

        default:
            header.foregroundStyle(Zoe.ink)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Day \(snapshot.dayNumber)").zoeLabelStyle(Zoe.peach)
            Text(snapshot.title)
                .font(.system(size: ZoeType.wordSafeSize(17, for: snapshot.title, fits: 11), weight: .semibold, design: .serif))
                .lineLimit(3)
            // The journey's mark, beneath the day's theme.
            Image("MountainLine")
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: family == .systemSmall ? 84 : 120)
                .foregroundStyle(Zoe.peach.opacity(0.9))
                .widgetAccentable()
                .accessibilityHidden(true)
                .padding(.top, 2)
            Spacer(minLength: 0)
            if snapshot.finishedToday {
                Text("Carried into today")
                    .font(.caption2)
                    .foregroundStyle(Zoe.inkMuted)
            } else {
                // As on the journey page: the practice, under its label.
                VStack(alignment: .leading, spacing: 2) {
                    Text("Today's practice")
                        .font(.system(size: 9, weight: .medium))
                        .tracking(1.8)
                        .textCase(.uppercase)
                        .foregroundStyle(Zoe.inkMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(snapshot.practiceTitle)
                        .font(.caption)
                        .foregroundStyle(Zoe.ink.opacity(0.9))
                        .lineLimit(family == .systemSmall ? 1 : 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The first sentence, with typographic quotes.
    static func tidy(_ text: String) -> String {
        JourneySnapshot.lockScreenVerse(from: text)
            .replacing(/"([^"]*)"/) { "\u{201C}\($0.1)\u{201D}" }
            .replacingOccurrences(of: "'", with: "\u{2019}")
    }
}
