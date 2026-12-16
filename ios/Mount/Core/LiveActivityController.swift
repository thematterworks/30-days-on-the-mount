import ActivityKit
import Foundation
import OSLog

/// Owns the day's Live Activity — at most one at a time.
///
/// Deliberately not main-actor isolated: `Activity` is not Sendable, so every
/// lookup, update and end happens inside one nonisolated call rather than
/// handing an activity across actors.
///
/// iOS ends a Live Activity after eight hours active (it lingers on the Lock
/// Screen up to four more), so a morning activity cannot carry through to the
/// evening check-in on its own. The server starts the evening one with the
/// push-to-start token, updates it with the activity's own token, and ends
/// it at midnight; opening the app does the same locally.
struct LiveActivityController: Sendable {
    var isAvailable: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// `until`: when the next day begins. After it, the activity shows as
    /// out of date ("a new day is waiting") until the app ends it.
    func startCarrying(_ day: JourneyDay, totalDays: Int, until: Date) async {
        await show(day: day, totalDays: totalDays, state: .init(phase: .carrying, prompt: nil), until: until)
    }

    func beginEveningCheckIn(_ day: JourneyDay, totalDays: Int, prompt: String, until: Date) async {
        await show(day: day, totalDays: totalDays, state: .init(phase: .eveningCheckIn, prompt: prompt), until: until)
    }

    /// The participant has reflected: the day settles into rest.
    func rest(dayNumber: Int) async {
        for activity in Activity<DayActivityAttributes>.activities where activity.attributes.dayNumber == dayNumber {
            await activity.update(ActivityContent(state: .init(phase: .rested, prompt: nil), staleDate: activity.content.staleDate))
        }
    }

    /// Ends any activity left from an earlier day.
    func endDays(before dayNumber: Int) async {
        for activity in Activity<DayActivityAttributes>.activities where activity.attributes.dayNumber < dayNumber {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Hands over Live Activity tokens as iOS issues them, for as long as the
    /// app runs: the push-to-start token, and each activity's update token
    /// (including activities the server started).
    @MainActor
    func watchTokens(
        onStartToken: @escaping @MainActor (String) -> Void,
        onActivityToken: @escaping @MainActor (Int, String) -> Void
    ) {
        Task {
            for await data in Activity<DayActivityAttributes>.pushToStartTokenUpdates {
                onStartToken(data.hexString)
            }
        }
        Task { @MainActor in
            for activity in Activity<DayActivityAttributes>.activities {
                Self.follow(activity, onActivityToken: onActivityToken)
            }
            for await activity in Activity<DayActivityAttributes>.activityUpdates {
                Self.follow(activity, onActivityToken: onActivityToken)
            }
        }
    }

    @MainActor
    private static func follow(
        _ activity: Activity<DayActivityAttributes>,
        onActivityToken: @escaping @MainActor (Int, String) -> Void
    ) {
        let day = activity.attributes.dayNumber
        Task { @MainActor in
            for await data in activity.pushTokenUpdates {
                onActivityToken(day, data.hexString)
            }
        }
    }

    func endAll() async {
        for activity in Activity<DayActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func show(day: JourneyDay, totalDays: Int, state: DayActivityAttributes.ContentState, until: Date) async {
        guard isAvailable else {
            Logger.liveActivity.info("Live Activities are disabled; skipping")
            return
        }
        let content = ActivityContent(state: state, staleDate: until)

        // Today's activity, if it already carries the day's scripture; one
        // started before the scripture was added is replaced below.
        if let existing = Activity<DayActivityAttributes>.activities.first(where: {
            $0.attributes.dayNumber == day.dayNumber && $0.attributes.scriptureReference != nil
        }) {
            await existing.update(content)
            return
        }
        // A different day's activity is still up — yesterday's. Replace it.
        await endAll()

        let attributes = DayActivityAttributes(
            dayNumber: day.dayNumber,
            totalDays: totalDays,
            title: day.title,
            practiceTitle: day.practiceTitle,
            scriptureReference: day.scriptureReference
        )
        do {
            // .token: the server can update it in the evening and end it at
            // midnight (its token reaches the server through watchTokens).
            _ = try Activity.request(attributes: attributes, content: content, pushType: .token)
        } catch {
            Logger.liveActivity.error("Could not start Live Activity: \(error.localizedDescription, privacy: .public)")
        }
    }
}

private extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
