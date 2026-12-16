import StoreKit
import SwiftUI

// MARK: Morning

/// A short word to lean on before the prayer sends the day out.
struct EncouragementScreen: View {
    let day: JourneyDay
    let isActive: Bool

    var body: some View {
        StoryStage {
            Text("For the road").zoeLabelStyle(Zoe.peach)
                .arrival(isActive, order: 0)
            Text(day.encouragement ?? "")
                .font(.zoeSerif(.title2))
                .multilineTextAlignment(.center)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
                .arrival(isActive, order: 1)
        }
    }
}

// MARK: Evening

/// The evening's first card: back from the day, before anything is asked.
/// The morning stays one tap away.
struct ComingBackScreen: View {
    let day: JourneyDay
    let isActive: Bool
    @Environment(\.showMorning) private var showMorning

    var body: some View {
        StoryStage {
            Text("Evening · Day \(day.dayNumber)").zoeLabelStyle(Zoe.peach)
                .arrival(isActive, order: 0)
            Text("Coming back")
                .font(.zoeDisplay(46, relativeTo: .largeTitle))
                .multilineTextAlignment(.center)
                .arrival(isActive, order: 1)
            Text("Take a breath. Let the day settle before you look at it.")
                .font(.zoeSerif(.title3).italic())
                .foregroundStyle(Zoe.ink.opacity(0.85))
                .multilineTextAlignment(.center)
                .lineSpacing(5)
                .arrival(isActive, order: 2)
            VStack(spacing: 8) {
                Text("This morning's practice").zoeLabelStyle()
                Text(day.practiceTitle)
                    .font(.zoeSerif(.title3))
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 18)
            .arrival(isActive, order: 3)
            if let showMorning {
                Button("See this morning again", action: showMorning)
                    .font(.footnote)
                    .foregroundStyle(Zoe.inkMuted)
                    .padding(.top, 10)
                    .arrival(isActive, order: 4)
            }
        }
    }
}

/// The evening ends in prayer: guided, a line at a time with a breath
/// between, so it can be prayed rather than read; or written, the whole
/// prayer at once, just as the guided one stands at its end. The choice is
/// the switch beside the sound button. Every line has its place from the
/// start, so nothing moves as the prayer unfolds: each one simply comes up
/// out of the dark, in time with the light's breathing. A tap brings the
/// next line sooner.
struct EveningPrayerScreen: View {
    let day: JourneyDay
    let isActive: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.requestReview) private var requestReview
    @State private var shown = 0
    @State private var isResting = false
    @State private var inhale = false
    @State private var pacer: Task<Void, Never>?

    /// One breath, in and out: the time a line is given.
    private static let breath: Double = 7

    /// A placeholder for days without their own, until the evening prayers
    /// are written.
    static let shared = [
        "Father, here we are at the end of this day.",
        "Thank you for where you met us in it, seen and unseen.",
        "Where we held on tight, we open our hands.",
        "Where we fell short, we rest in your mercy.",
        "Hold the ones we love tonight, and the ones we find hard to love.",
        "We give you this day. Let us rest in you.",
    ]

    private var lines: [String] {
        let own = day.eveningPrayer?
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return own?.isEmpty == false ? own! : Self.shared
    }

    private var isComplete: Bool { shown >= lines.count }
    private var isGuided: Bool { model.settings.guidedPrayer }

    var body: some View {
        ZStack {
            prayer
                .opacity(isResting ? 0 : 1)
                .blur(radius: isResting ? 8 : 0)
            rest
                .opacity(isResting ? 1 : 0)
                .scaleEffect(isResting ? 1 : 0.97)
        }
        .animation(.easeInOut(duration: 1.4), value: isResting)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.35), trigger: shown)
        .sensoryFeedback(.success, trigger: isResting)
        .onChange(of: isActive, initial: true) { _, active in
            if active { begin() } else { pacer?.cancel() }
        }
        .onChange(of: isGuided) { _, guided in
            // The switch in the corner: guided starts again from the top;
            // written is the whole prayer, as it stands at the guided end.
            pacer?.cancel()
            shown = 0
            if isActive { begin() }
        }
        .onDisappear { pacer?.cancel() }
    }

    private var prayer: some View {
        StoryStage {
            Text("Evening prayer").zoeLabelStyle(Zoe.peach)

            // The breath: a soft light that swells as we breathe in and
            // settles as we breathe out.
            Circle()
                .fill(RadialGradient(colors: [Zoe.peach.opacity(0.45), Zoe.peach.opacity(0)], center: .center, startRadius: 0, endRadius: 40))
                .frame(width: 80, height: 80)
                .scaleEffect(inhale ? 1.25 : 0.75)
                .opacity(inhale ? 1 : 0.5)
                .animation(reduceMotion ? nil : .easeInOut(duration: Self.breath / 2).repeatForever(autoreverses: true), value: inhale)
                .accessibilityHidden(true)

            VStack(spacing: 16) {
                ForEach(Array(lines.enumerated()), id: \.offset) { position, line in
                    let isHere = position < shown
                    let isCurrent = position == shown - 1
                    Text(line)
                        .font(.zoeSerif(.title3))
                        .foregroundStyle(Zoe.ink)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(isHere ? (isCurrent || isComplete ? 1 : 0.5) : 0)
                        .blur(radius: isHere ? 0 : 6)
                        .offset(y: isHere ? 0 : 8)
                        .animation(.easeOut(duration: 2.2), value: isHere)
                        .animation(.easeInOut(duration: 1.6), value: isCurrent)
                        .accessibilityHidden(!isHere)
                }
            }

            // Amen has its place from the start, so the prayer above never
            // shifts when it arrives.
            Button(action: amen) {
                Text("Amen")
                    .font(.zoeSerif(.title3))
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Zoe.peach, in: Capsule())
                    .foregroundStyle(Zoe.deep)
            }
            .buttonStyle(.plain)
            .padding(.top, 18)
            .opacity(isComplete ? 1 : 0)
            .animation(.easeInOut(duration: isGuided ? 1.8 : 0.6).delay(isComplete && isGuided ? 1.2 : 0), value: isComplete)
            .disabled(!isComplete)
        }
        .contentShape(Rectangle())
        .onTapGesture { if !isComplete { advance() } }
    }

    private var rest: some View {
        VStack(spacing: 18) {
            Image(systemName: "moon.stars")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Zoe.peach)
            Text("Rest well")
                .font(.zoeSerif(.largeTitle))
            Text("Tomorrow opens in the morning.")
                .font(.zoeSerif(.body).italic())
                .foregroundStyle(Zoe.inkMuted)
        }
        .allowsHitTesting(false)
    }

    /// Starts the light breathing and the lines coming, a breath apart,
    /// after a moment to arrive.
    private func begin() {
        inhale = true
        guard isGuided else {
            // Written: the prayer as the guided one ends, already in place.
            var settled = Transaction()
            settled.disablesAnimations = true
            withTransaction(settled) { shown = lines.count }
            return
        }
        guard !isComplete else { return }
        schedule(after: shown == 0 ? 1.4 : Self.breath)
    }

    private func schedule(after delay: Double) {
        pacer?.cancel()
        pacer = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            advance()
        }
    }

    /// The next line, and the breath before the one after it.
    private func advance() {
        guard !isComplete else { return }
        shown += 1
        if isComplete { pacer?.cancel() } else { schedule(after: Self.breath) }
    }

    private func amen() {
        pacer?.cancel()
        let asksForRating = claimRatingMoment()
        model.journey.closeEvening(of: day.dayNumber)
        isResting = true
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            dismiss()
            // Once the day has closed, on the Journey page: Apple decides
            // whether the request is actually shown.
            if asksForRating {
                try? await Task.sleep(for: .seconds(1.2))
                requestReview()
            }
        }
    }

    /// Two moments to ask for a rating, each only once: a week in, when
    /// someone knows what the practice is to them, and at the journey's end.
    private func claimRatingMoment() -> Bool {
        let journey = model.journey
        let number = day.dayNumber
        guard number == journey.progress.currentDay,
              number == 7 || number == journey.totalDays else { return false }
        let key = "rating.askedAfterDay.\(number)"
        guard !SharedStore.defaults.bool(forKey: key) else { return false }
        SharedStore.defaults.set(true, forKey: key)
        return true
    }
}

/// Guided or written, beside the sound button while the evening prayer is
/// on screen. Remembered for every evening after.
struct PrayerModeToggle: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = model.settings
        Button {
            settings.guidedPrayer.toggle()
        } label: {
            Label(settings.guidedPrayer ? "Guided" : "Written",
                  systemImage: settings.guidedPrayer ? "wind" : "text.alignleft")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Zoe.ink.opacity(0.75))
                .contentTransition(.symbolEffect(.replace))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .zoeGlass(in: Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: settings.guidedPrayer)
        .accessibilityLabel(settings.guidedPrayer ? "Guided prayer. Switch to written" : "Written prayer. Switch to guided")
    }
}
