import SwiftUI

/// A day's guided story: the same six screens, in the same order, as
/// components/journey/GuidedStory.tsx — Hook, Scripture, Teaching, Exegesis,
/// Word study, Reflection, Surrender — swiped through vertically, a card at a time, like
/// the welcome tour (and YouVersion's guided scripture), with the very same
/// paging. A long card — the teaching — scrolls through its full text within
/// itself, its mark on the edge filling as it's read; pulling on past its end
/// turns to the next card (StoryPage).
///
/// Entering *today's* story for the first time begins at the threshold: a few
/// breaths before the reading, which can be stepped past at any moment.
struct GuidedStoryView: View {
    let day: JourneyDay
    /// Opened from a notification: straight to "Going deeper" (midday) or
    /// the reflection (evening), past the threshold.
    var opensAt: StoryScreen?
    /// Which half of the day: the morning's invitation, the evening's
    /// reflection, or both, for a day being revisited.
    @State var part: StoryPart

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var page: Int? = 0
    /// How far through the current card the reader is — kept apart so a
    /// scroll redraws only the marks, not every card.
    @State private var reading = StoryReading()
    @State private var hasCrossed = false

    init(day: JourneyDay, opensAt: StoryScreen? = nil, part: StoryPart) {
        self.day = day
        self.opensAt = opensAt
        // A notification into the evening opens the evening.
        let evening = opensAt.map { StoryScreen.evening.contains($0) } ?? false
        _part = State(initialValue: evening && part == .morning ? .evening : part)
    }

    var body: some View {
        let screens = StoryScreen.screens(for: day, part: part)
        ZStack {
            if hasCrossed || !showsThreshold {
                story(screens)
                    .transition(.opacity)
            } else {
                ThresholdView(day: day) {
                    withAnimation(.easeInOut(duration: 0.8)) { hasCrossed = true }
                }
                .transition(.opacity)
            }
        }
        .background(ZoeAtmosphere(glow: glow(for: screens)))
        // From the evening, back to the morning: the same story, from its top.
        .environment(\.showMorning, part == .evening ? {
            withAnimation(.easeInOut(duration: 0.6)) {
                part = .whole
                page = 0
            }
        } : nil)
        .animation(.easeInOut(duration: 0.6), value: index)
        .onDisappear { model.audio.stopSpeaking() }
    }

    /// The card on screen.
    private var index: Int { page ?? 0 }

    /// `-previewStoryCard N` opens at a card, for walkthroughs.
    private static var startingCard: Int {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-previewStoryCard"), arguments.indices.contains(index + 1) {
            return Int(arguments[index + 1]) ?? 0
        }
        #endif
        return 0
    }

    /// Only the first entry into today's story pauses at the threshold.
    /// Returning to a finished day, or an earlier one, goes straight in.
    private var showsThreshold: Bool {
        model.settings.thresholdBreaths
            && opensAt == nil
            && part != .evening
            && day.dayNumber == model.journey.progress.currentDay
            && !model.journey.hasFinished(day.dayNumber)
    }

    /// The first light gathers on the screens that ask for stillness.
    private func glow(for screens: [StoryScreen]) -> Double {
        guard hasCrossed || !showsThreshold else { return 1 }
        switch screens.indices.contains(index) ? screens[index] : .hook {
        case .hook, .surrender, .eveningPrayer: return 0.9
        case .scripture: return 0.7
        default: return 0.35
        }
    }

    private func story(_ screens: [StoryScreen]) -> some View {
        // The buttons sit in their own row above the cards, not on the
        // scroll view: attached to it (as an overlay or a safe-area bar),
        // their taps went to the scroll view instead.
        VStack(spacing: 0) {
            topBar
            cards(screens)
                // A fresh set of cards when the half changes (the evening
                // opening onto the morning), not the old ones relabelled.
                .id(part)
                .transition(.opacity)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            SoundToggle()
            Spacer()
            StoryCloseButton { dismiss() }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func cards(_ screens: [StoryScreen]) -> some View {
        // The welcome's paging exactly: a card a screen, native paging, the
        // same fade between cards.
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(Array(screens.enumerated()), id: \.element) { position, screen in
                    StoryPage(isActive: index == position, reading: reading) { direction in
                        turn(by: direction, count: screens.count)
                    } content: {
                        content(for: screen, isActive: index == position)
                            // Clear of the home indicator.
                            .padding(.top, 16)
                            .padding(.bottom, 40)
                            .readableWidth()
                    }
                    .containerRelativeFrame([.horizontal, .vertical])
                    .scrollTransition(.interactive, axis: .vertical) { view, phase in
                        view
                            .opacity(phase.isIdentity ? 1 : 0.15)
                            .blur(radius: phase.isIdentity ? 0 : 5)
                    }
                    .id(position)
                }
            }
            .scrollTargetLayout()
            // UIKit's fast deceleration: cards settle briskly,
            // without paging's hard snap.
            .background(ScrollDeceleration(rate: 0.99))
        }
        .scrollTargetBehavior(GentlePaging())
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .ignoresSafeArea(edges: .bottom)
        // A long card's text fades away beneath the buttons rather than
        // running under them.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 56)
                Color.black
            }
        }
        .environment(\.briskArrivals, true)
        .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.75), trigger: index)
        .task {
            var start = opensAt.flatMap { screens.firstIndex(of: $0) } ?? 0
            #if DEBUG
            if Self.startingCard > 0 { start = Self.startingCard }
            #endif
            guard start > 0 else { return }
            await Task.yield()
            page = start
        }
        .overlay(alignment: .trailing) {
            StoryMarks(count: screens.count, index: index, reading: reading)
                .padding(.trailing, 14)
                .accessibilityElement()
                .accessibilityLabel("Card \(index + 1) of \(screens.count)")
        }
    }

    /// Turns from a long card read to its end (or pulled back past its top).
    private func turn(by direction: Int, count: Int) {
        let next = min(max(index + direction, 0), count - 1)
        guard next != index else { return }
        withAnimation(.smooth(duration: 0.38)) { page = next }
    }

    @ViewBuilder
    private func content(for screen: StoryScreen, isActive: Bool) -> some View {
        switch screen {
        case .hook: HookScreen(day: day, isActive: isActive)
        case .scripture: ScriptureScreen(day: day, isActive: isActive)
        case .teaching: TeachingScreen(day: day, isActive: isActive)
        case .exegesis: ExegesisScreen(day: day, isActive: isActive)
        case .wordStudy: WordStudyScreen(day: day, isActive: isActive)
        case .encouragement: EncouragementScreen(day: day, isActive: isActive)
        case .surrender: SurrenderScreen(day: day, isActive: isActive)
        case .comingBack: ComingBackScreen(day: day, isActive: isActive)
        case .reflection: ReflectionScreen(day: day, isActive: isActive)
        case .together: WalkingWithOthersScreen(day: day, isActive: isActive)
        case .eveningPrayer: EveningPrayerScreen(day: day, isActive: isActive)
        }
    }
}

/// How far the reader is through the card on screen, 0 to 1.
@MainActor
@Observable
final class StoryReading {
    var progress: Double = 1
}

/// The marks on the edge, reading the progress themselves so a scroll
/// redraws only them.
private struct StoryMarks: View {
    let count: Int
    let index: Int
    let reading: StoryReading

    var body: some View {
        SceneMarks(count: count, index: index, progress: reading.progress)
    }
}

/// One card, a screen tall. A card that fits sits still, and a swipe turns
/// it like a page of the welcome. A card longer than the screen scrolls
/// within itself; pulling past its end turns to the next card, and past its
/// top, back to the one before.
private struct StoryPage<Content: View>: View {
    let isActive: Bool
    let reading: StoryReading
    let onTurn: (Int) -> Void
    @ViewBuilder let content: Content

    @State private var position = Position()
    @State private var pullAtRelease: CGFloat = 0

    /// How far past an end the reader pulls before the card turns.
    private static var turnDistance: CGFloat { 64 }

    struct Position: Equatable {
        var offset: CGFloat = 0
        var maxOffset: CGFloat = 0
        /// Past the end (positive) or the top (negative).
        var pull: CGFloat { offset < 0 ? offset : max(offset - maxOffset, 0) }
        var progress: Double { maxOffset > 0 ? Double(min(max(offset / maxOffset, 0), 1)) : 1 }
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
                .frame(maxHeight: .infinity)
                .onChange(of: isActive, initial: true) { _, active in
                    if active { reading.progress = 1 }
                }
            ScrollView(.vertical) { content }
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: Position.self) { geometry in
                    Position(
                        offset: geometry.contentOffset.y + geometry.contentInsets.top,
                        maxOffset: max(geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom - geometry.containerSize.height, 0)
                    )
                } action: { _, new in
                    position = new
                    pullAtRelease = abs(new.pull) > abs(pullAtRelease) ? new.pull : pullAtRelease
                    if isActive { reading.progress = new.progress }
                }
                .onScrollPhaseChange { old, new in
                    if new == .interacting { pullAtRelease = 0 }
                    if old == .interacting, new != .interacting {
                        if pullAtRelease > Self.turnDistance { onTurn(1) } else if pullAtRelease < -Self.turnDistance { onTurn(-1) }
                    }
                }
                .onChange(of: isActive, initial: true) { _, active in
                    if active { reading.progress = position.progress }
                }
        }
    }
}

/// A day has two halves, like a breath: the morning's invitation, carried
/// out into the day, and the evening's reflection on how it went.
enum StoryPart: Hashable, Sendable {
    case morning, evening
    /// Both halves in one story: a day being revisited.
    case whole
}

enum StoryScreen: Hashable {
    case hook, scripture, teaching, exegesis, wordStudy, encouragement, surrender
    case comingBack, reflection, together, eveningPrayer

    static let morning: [StoryScreen] = [.hook, .scripture, .teaching, .exegesis, .wordStudy, .encouragement, .surrender]
    static let evening: [StoryScreen] = [.comingBack, .reflection, .together, .eveningPrayer]

    /// Screens with nothing to show are left out rather than rendered empty:
    /// the teaching video, which only some days have, and the word study,
    /// for a day without one.
    static func screens(for day: JourneyDay, part: StoryPart = .morning) -> [StoryScreen] {
        let screens: [StoryScreen] = switch part {
        case .morning: morning
        case .evening: evening
        // A day already lived runs straight on from the word study into
        // the evening: no sending out again, no coming back.
        case .whole: morning.filter { $0 != .surrender } + evening.filter { $0 != .comingBack }
        }
        return screens
            .filter { $0 != .teaching || day.teachingVideoURL != nil }
            .filter { $0 != .wordStudy || DayWord.for(day.dayNumber) != nil }
            .filter { $0 != .encouragement || day.encouragement != nil }
    }
}

extension EnvironmentValues {
    /// From the evening's first card: open this morning's story again.
    @Entry var showMorning: (() -> Void)?
}

/// The shared stage every story screen sits on: centered, generous margins.
struct StoryStage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 24) { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 32)
    }
}

/// The threshold before today's story: the day's own invitation to slow
/// down and be present with God (curriculum_days.threshold_title and
/// threshold_line, edited in the admin), and a ring that breathes three
/// times. Enter whenever you are ready.
private struct ThresholdView: View {
    let day: JourneyDay
    let onEnter: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breath = 0
    @State private var expanded = false
    @State private var cue = "Breathe in"

    private let breaths = 3
    private let halfBreath: Duration = .seconds(4)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                StoryCloseButton { dismiss() }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            Spacer()

            Text("Day \(day.dayNumber)").zoeLabelStyle(Zoe.peach)
                .padding(.bottom, 14)
            Text(day.thresholdTitle ?? "Pause here")
                .font(.zoeDisplay(40))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 32)
            Text(day.thresholdLine ?? "Take three slow breaths. God is here with you.")
                .font(.zoeSerif(.body).italic())
                .foregroundStyle(Zoe.ink.opacity(0.82))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 40)
                .padding(.top, 14)

            ZStack {
                Circle().stroke(Zoe.peach.opacity(0.15), lineWidth: 1)
                Circle()
                    .stroke(Zoe.peach.opacity(0.7), lineWidth: 1.5)
                    .scaleEffect(expanded ? 1 : 0.45)
                    .blur(radius: expanded ? 0 : 1)
                Circle()
                    .fill(RadialGradient(colors: [Zoe.peach.opacity(0.25), .clear], center: .center, startRadius: 0, endRadius: 90))
                    .scaleEffect(expanded ? 1 : 0.45)
                Text(cue)
                    .font(.zoeSerif(.callout).italic())
                    .foregroundStyle(Zoe.inkMuted)
                    .contentTransition(.opacity)
            }
            .frame(width: 200, height: 200)
            .padding(.vertical, 40)
            .accessibilityHidden(true)

            Spacer()

            Button {
                // A soft tap as the threshold gives way to the day.
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.8)
                onEnter()
            } label: {
                Text(breath >= breaths ? "Enter" : "Enter now")
                    .font(.zoeSerif(.title3))
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(breath >= breaths ? Zoe.peach : Zoe.peach.opacity(0), in: Capsule())
                    .overlay(Capsule().strokeBorder(Zoe.peach.opacity(0.6)))
                    .foregroundStyle(breath >= breaths ? Zoe.deep : Zoe.peach)
                    .animation(.easeInOut(duration: 0.6), value: breath)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 32)
            .readableWidth(460)
            .padding(.bottom, 24)
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.4), trigger: expanded)
        .task { await breathe() }
    }

    private func breathe() async {
        guard !reduceMotion else {
            breath = breaths
            cue = "When you're ready"
            return
        }
        for count in 1...breaths {
            withAnimation(.easeInOut(duration: 4)) { cue = "Breathe in"; expanded = true }
            try? await Task.sleep(for: halfBreath)
            withAnimation(.easeInOut(duration: 4)) { cue = "Breathe out"; expanded = false }
            try? await Task.sleep(for: halfBreath)
            breath = count
        }
        withAnimation { cue = "When you're ready" }
    }
}

/// A card a swipe, like paging, but the card eases into place at the scroll
/// view's deceleration (see ScrollDeceleration) instead of paging's quick snap.
struct GentlePaging: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let height = context.containerSize.height
        guard height > 0 else { return }
        let last = max(((context.contentSize.height / height).rounded()) - 1, 0)
        let from = (context.originalTarget.rect.minY / height).rounded()
        // Wherever the swipe would have carried it, at most one card on.
        let landing = (target.rect.minY / height).rounded()
        let page = min(max(landing, from - 1, 0), from + 1, last)
        target.rect.origin.y = page * height
    }
}

/// Sets the enclosing UIScrollView's deceleration rate, which SwiftUI doesn't
/// expose: 0.998 is UIKit's normal, 0.99 its fast. Placed in the scroll
/// view's content, it finds the scroll view once it's in the hierarchy.
struct ScrollDeceleration: UIViewRepresentable {
    let rate: CGFloat

    func makeUIView(context: Context) -> Probe { Probe(rate: rate) }
    func updateUIView(_ view: Probe, context: Context) { view.rate = rate; view.apply() }

    final class Probe: UIView {
        var rate: CGFloat
        init(rate: CGFloat) {
            self.rate = rate
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        func apply() {
            var view = superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            (view as? UIScrollView)?.decelerationRate = UIScrollView.DecelerationRate(rawValue: rate)
        }
    }
}

/// The story's close button: a small glass circle, with a fingertip-sized
/// target around it. At 34 points the circle alone was easy to miss in the
/// corner, so taps landed on nothing and it took several to close.
struct StoryCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Zoe.ink)
                .frame(width: 34, height: 34)
                .zoeGlass(in: Circle())
                .frame(width: 52, height: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The larger target shouldn't move the circle off its corner.
        .padding(-9)
        .accessibilityLabel("Close")
    }
}
