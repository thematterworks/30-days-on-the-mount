import Foundation
import Observation
import OSLog
import WidgetKit

/// A day's reflection and the Curious Inspector's question back — what the
/// back of a completed day's card shows.
struct SavedReflection: Codable, Hashable, Sendable {
    let text: String
    let question: String
}

@MainActor
@Observable
final class JourneyStore {
    private(set) var days: [JourneyDay] = []
    private(set) var progress: JourneyProgress
    private(set) var loadError: String?
    private(set) var reflections: [Int: SavedReflection]
    /// Days whose evening reflection was closed with its prayer.
    private(set) var closedEvenings: Set<Int>

    private let source: any CurriculumSource
    private let service: (any JourneyService)?
    private let liveActivity: LiveActivityController
    private let settings: SettingsStore
    private static let progressKey = "journey.progress.v1"
    private static let reflectionsKey = "journey.reflections.v1"
    private static let dawnKey = "journey.lastDawnSeen.v1"
    private static let eveningsKey = "journey.closedEvenings.v1"

    init(source: any CurriculumSource, service: (any JourneyService)?, liveActivity: LiveActivityController, settings: SettingsStore) {
        self.source = source
        self.service = service
        self.liveActivity = liveActivity
        self.settings = settings
        progress = SharedStore.defaults.data(forKey: Self.progressKey)
            .flatMap { try? JSONDecoder().decode(JourneyProgress.self, from: $0) }
            ?? JourneyProgress(currentDay: 1)
        reflections = SharedStore.defaults.data(forKey: Self.reflectionsKey)
            .flatMap { try? JSONDecoder().decode([Int: SavedReflection].self, from: $0) } ?? [:]
        closedEvenings = Set(SharedStore.defaults.array(forKey: Self.eveningsKey) as? [Int] ?? [])
    }

    var totalDays: Int { days.count }
    var today: JourneyDay? { day(progress.currentDay) }

    func day(_ number: Int) -> JourneyDay? {
        days.first { $0.dayNumber == number }
    }

    func state(of number: Int) -> DayState { progress.state(of: number) }
    func canOpen(_ number: Int) -> Bool { progress.canOpen(number) && day(number) != nil }
    func hasFinished(_ number: Int) -> Bool { progress.finishedStories.contains(number) }

    /// The last day is open and has been carried: the summit page appears.
    var hasReachedSummit: Bool {
        totalDays > 0 && progress.currentDay >= totalDays && hasFinished(totalDays)
    }

    func load() async {
        do {
            days = try await source.loadDays()
            loadError = nil
            publishSnapshot()
        } catch {
            loadError = error.localizedDescription
            Logger.app.error("Curriculum failed to load: \(error.localizedDescription, privacy: .public)")
            return
        }
        await sync()
    }

    /// Takes the server's word on where the participant is and on each open
    /// day's content. The bundled curriculum stays the base — it is what
    /// opens instantly and offline — and anything edited in the admin since
    /// this build shipped is laid over it.
    func sync() async {
        guard let service else { return }
        let remote: JourneyRemoteState
        do {
            remote = try await service.fetch()
        } catch {
            Logger.app.error("Journey sync failed: \(error.localizedDescription, privacy: .public)")
            return
        }

        let updates = Dictionary(remote.days.map { ($0.dayNumber, $0) }, uniquingKeysWith: { _, last in last })
        days = days.map { day in updates[day.dayNumber].map(day.overlaid) ?? day }

        let currentDay = min(max(remote.currentDay, 1), max(totalDays, 1))
        if currentDay != progress.currentDay {
            progress.currentDay = currentDay
        }
        // A new morning: yesterday's Live Activity has done its work.
        await liveActivity.endDays(before: currentDay)
        persist()
        // The widgets and the watch show the day the server says it is.
        publishSnapshot()
    }

    /// The participant finished the day's guided story and carried the
    /// practice out with them. Only today's story starts a Live Activity —
    /// revisiting an earlier day is reading, not carrying.
    func finishStory(of day: JourneyDay) async {
        progress.finishedStories.insert(day.dayNumber)
        persist()
        if day.dayNumber == progress.currentDay, settings.liveActivities {
            await liveActivity.startCarrying(day, totalDays: totalDays, until: nextDayBegins())
        }
    }

    func saveReflection(_ text: String, question: String, for dayNumber: Int) {
        reflections[dayNumber] = SavedReflection(text: text, question: question)
        if let data = try? JSONEncoder().encode(reflections) {
            SharedStore.defaults.set(data, forKey: Self.reflectionsKey)
        }
        // Having reflected, the day can rest.
        if dayNumber == progress.currentDay {
            Task { await liveActivity.rest(dayNumber: dayNumber) }
        }
    }

    // MARK: The two halves of a day

    /// The hour the evening opens: eleven hours after the morning, the same
    /// hour the evening check-in comes.
    var eveningHour: Int { (settings.morningHour + 11) % 24 }

    /// Whether it's evening now: from the evening hour until midnight, when
    /// the day turns over. (A late morning hour would put the evening past
    /// midnight, into the next day; it opens at nine instead.)
    func isEvening(now: Date = .now, calendar: Calendar = .current) -> Bool {
        calendar.component(.hour, from: now) >= eveningOpens
    }

    /// The hour the evening opens, always before midnight.
    var eveningOpens: Int { eveningHour > settings.morningHour ? eveningHour : 21 }

    /// The evening is done once it's been reflected on or closed in prayer.
    func hasClosedEvening(_ number: Int) -> Bool {
        closedEvenings.contains(number) || reflections[number] != nil
    }

    /// The evening prayer said: the day can rest.
    func closeEvening(of number: Int) {
        closedEvenings.insert(number)
        SharedStore.defaults.set(Array(closedEvenings), forKey: Self.eveningsKey)
        if number == progress.currentDay {
            Task { await liveActivity.rest(dayNumber: number) }
        }
    }

    /// Which half a day opens to when nothing more specific is asked for (a
    /// notification, the widget): today's morning until it's carried, then
    /// its evening; an earlier day, or a finished one, whole.
    func defaultPart(for number: Int) -> StoryPart {
        guard number == progress.currentDay else { return .whole }
        if !hasFinished(number) { return .morning }
        return hasClosedEvening(number) ? .whole : .evening
    }

    /// The question the Lock Screen asks in the evening. Soft and open:
    /// nothing to mark, only an invitation to say how it went.
    static let eveningQuestion = "How did today go for you?"

    /// Moves today's Live Activity along with the clock when the app opens:
    /// from the morning's practice to the evening question once the evening
    /// hour comes, until the participant has reflected. iOS gives the app no
    /// chance to do this on its own while closed.
    func updateLiveActivityForTimeOfDay(now: Date = .now, calendar: Calendar = .current) async {
        guard settings.liveActivities, let today, progress.hasFinishedToday,
              reflections[today.dayNumber] == nil else { return }
        guard isEvening(now: now, calendar: calendar) else { return }
        await liveActivity.beginEveningCheckIn(today, totalDays: totalDays, prompt: Self.eveningQuestion, until: nextDayBegins(after: now, calendar: calendar))
    }

    /// True exactly once per day: the first time today's card is seen after
    /// the morning unlocks it. Drives the dawn animation, which should mark
    /// the day turning over — not replay on every visit.
    func claimDawn(for dayNumber: Int) -> Bool {
        guard dayNumber == progress.currentDay,
              dayNumber > SharedStore.defaults.integer(forKey: Self.dawnKey) else { return false }
        SharedStore.defaults.set(dayNumber, forKey: Self.dawnKey)
        return true
    }

    func clearLocalData() {
        progress = JourneyProgress(currentDay: 1)
        reflections = [:]
        closedEvenings = []
        for key in [Self.progressKey, Self.reflectionsKey, Self.dawnKey, Self.eveningsKey] {
            SharedStore.defaults.removeObject(forKey: key)
        }
        publishSnapshot()
    }

    #if DEBUG
    /// `-previewDay N`: starts a walkthrough partway through the journey.
    func setCurrentDayForPreview(_ day: Int) {
        progress.currentDay = max(1, day)
        persist()
    }

    /// `-previewCarried`: today's morning already carried out, so the
    /// journey shows the evening's side of the day.
    func carryTodayForPreview() {
        progress.finishedStories.insert(progress.currentDay)
        persist()
    }

    /// `-previewSummit`: every day carried but a few, to see the summit.
    func reachSummitForPreview() {
        progress.currentDay = 31
        progress.finishedStories = Set(1...31).subtracting([6, 13, 22])
        persist()
    }

    /// Stands in for the morning push in preview builds, which have no server
    /// to advance current_day.
    func advanceDayForPreview() async {
        guard progress.currentDay < totalDays else { return }
        progress.currentDay += 1
        persist()
        await liveActivity.endAll()
    }
    #endif

    private func persist() {
        if let data = try? JSONEncoder().encode(progress) {
            SharedStore.defaults.set(data, forKey: Self.progressKey)
        }
        publishSnapshot()
    }

    /// Called when something the widgets show changes outside the journey,
    /// such as the morning hour.
    func refreshWidgets() { publishSnapshot() }

    /// Hands the widgets (and the watch) just what they render, then asks
    /// them to redraw.
    private func publishSnapshot() {
        guard let today else { return }
        var snapshot = snapshot(of: today, finished: progress.hasFinishedToday)
        // Tomorrow, and the moment it begins: midnight, when the server moves
        // the participant on. (The morning invitation follows at their hour.)
        if let next = day(today.dayNumber + 1) {
            snapshot.following = [self.snapshot(of: next, finished: false)]
            snapshot.turnsAt = nextDayBegins()
        }
        SharedStore.saveSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        WatchBridge.shared.send(snapshot)
    }

    private func snapshot(of day: JourneyDay, finished: Bool) -> JourneySnapshot {
        JourneySnapshot(
            dayNumber: day.dayNumber,
            totalDays: totalDays,
            title: day.title,
            practiceTitle: day.practiceTitle,
            hookText: day.hookText,
            finishedToday: finished,
            updatedAt: .now,
            verse: JourneySnapshot.lockScreenVerse(from: day.scriptureText),
            verseReference: day.scriptureReference,
            eveningPrompt: day.eveningPrompt,
            eveningHour: eveningOpens
        )
    }

    /// The next midnight: when a new day begins, on the server, in the app
    /// and in the widgets.
    func nextDayBegins(after date: Date = .now, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: date, matching: DateComponents(hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime)
            ?? calendar.startOfDay(for: date).addingTimeInterval(86_400)
    }
}
