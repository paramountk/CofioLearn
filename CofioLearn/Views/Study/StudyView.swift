import SwiftUI
import SwiftData

/// What to study. Presented as a full-screen deck.
struct StudyRequest: Identifiable, Hashable {
    enum Filter: Hashable { case all, starred, needsWork }

    let id = UUID()
    var setID: String
    var miniSetID: String?
    var shuffle = false
    var filter: Filter = .all
}

/// Swipe-to-grade study deck. Swipe right (or tap ✓) when you knew it,
/// left (or tap ↺) to see it again later in the session.
struct StudyView: View {
    @Environment(ContentStore.self) private var content
    @Environment(StoreManager.self) private var store
    @Environment(StudyProfile.self) private var profile
    @Environment(\.modelContext) private var modelContext
    @Environment(\.contentLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @Query private var progressRecords: [SetProgress]

    let request: StudyRequest

    @State private var deck: [Flashcard] = []
    @State private var index = 0
    @State private var flipped = false
    @State private var drag: CGSize = .zero
    @State private var knownCount = 0
    @State private var againCount = 0
    @State private var requeued: Set<String> = []
    @State private var history: [Int] = []
    @State private var finished = false
    @State private var sessionStart = Date.now
    @State private var tutorCard: Flashcard?
    @State private var showPaywall = false
    @State private var showGoalToast = false
    @State private var flipTick = 0

    init(request: StudyRequest) {
        self.request = request
        let setID = request.setID
        _progressRecords = Query(filter: #Predicate<SetProgress> { $0.setID == setID })
    }

    private var set: FlashcardSet? { content.set(request.setID) }
    private var subject: Subject? { self.set.flatMap { content.subject($0.subjectID) } }
    private var accent: Color { subject?.color ?? Theme.brand }
    private var owned: Bool { self.set.map { store.hasSetAccess($0, content: content) } ?? false }
    private var progress: SetProgress? { progressRecords.first }
    private var current: Flashcard? { deck.indices.contains(index) ? deck[index] : nil }

    var body: some View {
        NavigationStack {
            Group {
                if deck.isEmpty {
                    ContentUnavailableView("No cards to study", systemImage: "rectangle.stack",
                                           description: Text("Try another filter or study the whole set."))
                } else if finished {
                    SessionSummaryView(
                        known: knownCount, again: againCount, owned: owned, accent: accent,
                        onRestart: restart, onReviewMissed: reviewMissed,
                        onUnlock: { showPaywall = true }, onDone: close
                    )
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                } else {
                    deckView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(accent.opacity(0.06).ignoresSafeArea())
            .navigationTitle(set?.name(language) ?? "")
            .inlineNavigationTitle()
            .toolbar { toolbar }
        }
        .overlay(alignment: .top) { goalToast }
        .onAppear(perform: buildDeck)
        .onChange(of: index, initial: true) { prefetchUpcoming() }
        .onChange(of: deck.map(\.id)) { prefetchUpcoming() }
        .onDisappear(perform: flushTime)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { flushTime() } else { sessionStart = .now }
        }
        .sheet(item: $tutorCard) { card in
            TutorView(card: card, setName: set?.name(language) ?? "")
        }
        .sheet(isPresented: $showPaywall) {
            if let set { PaywallView(set: set) }
        }
        .sensoryFeedback(.success, trigger: knownCount)
        .sensoryFeedback(.impact(weight: .light), trigger: flipTick)
    }

    /// Warms the image cache for the next few cards so flips are instant.
    private func prefetchUpcoming() {
        guard !deck.isEmpty else { return }
        let upcoming = deck[index..<min(index + 4, deck.count)].filter(\.isImageCard)
        CardImageStore.shared.prefetch(Array(upcoming), language: language)
    }

    // MARK: Deck

    private var deckView: some View {
        VStack(spacing: 18) {
            // Progress through this session
            VStack(spacing: 6) {
                ProgressView(value: Double(index), total: Double(max(deck.count, 1)))
                    .tint(accent)
                HStack {
                    Text("Card \(index + 1) of \(deck.count)")
                    Spacer()
                    if !owned { Chip(text: "Free preview", tint: Theme.success) }
                    Label("\(knownCount)", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
                    Label("\(againCount)", systemImage: "arrow.counterclockwise.circle.fill").foregroundStyle(Theme.streak)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
            .padding(.horizontal)

            ZStack {
                // Peek at the next card underneath for depth.
                if deck.indices.contains(index + 1) {
                    RoundedRectangle(cornerRadius: 28)
                        .fill(.background)
                        .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
                        .scaleEffect(0.94)
                        .offset(y: 14)
                }
                if let card = current {
                    FlashcardView(card: card, accent: accent, flipped: flipped, miniSetLabel: miniSetName(card))
                        .overlay { swipeStamp }
                        .offset(x: drag.width, y: drag.height * 0.2)
                        .rotationEffect(.degrees(Double(drag.width) / 22))
                        .gesture(swipeGesture)
                        .onTapGesture { flip() }
                        .id(card.id + "\(index)")
                        .transition(.asymmetric(insertion: .scale(scale: 0.94).combined(with: .opacity),
                                                removal: .opacity))
                }
            }
            .padding(.horizontal)
            .frame(maxHeight: 520)

            Text(flipped ? "Swipe right if you knew it, left to see it again" : "Tap the card to reveal the answer")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)

            controls
        }
        .padding(.vertical)
    }

    private var controls: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button { goBack() } label: {
                    Image(systemName: "arrow.uturn.backward").frame(width: 30, height: 40)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(history.isEmpty)
                .accessibilityLabel("Previous card")

                Button { grade(knewIt: false) } label: {
                    Label("Again", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.glass(.regular.tint(Theme.streak.opacity(0.35))))
                .keyboardShortcut(.leftArrow, modifiers: [])

                Button { grade(knewIt: true) } label: {
                    Label("Got it", systemImage: "checkmark")
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.success)
                .keyboardShortcut(.rightArrow, modifiers: [])

                Button { flip() } label: {
                    Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90").frame(width: 30, height: 40)
                }
                .buttonBorderShape(.circle)
                .buttonStyle(.glass)
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityLabel("Flip card")
            }
            .font(.headline)
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private var swipeStamp: some View {
        let amount = min(1, abs(drag.width) / 120)
        if drag.width != 0 {
            let knew = drag.width > 0
            RoundedRectangle(cornerRadius: 28)
                .fill((knew ? Theme.success : Theme.streak).opacity(0.18 * amount))
                .overlay(alignment: knew ? .topLeading : .topTrailing) {
                    Label(knew ? "Got it" : "Again", systemImage: knew ? "checkmark" : "arrow.counterclockwise")
                        .font(.title3.bold())
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .foregroundStyle(.white)
                        .background(knew ? Theme.success : Theme.streak, in: .capsule)
                        .rotationEffect(.degrees(knew ? -12 : 12))
                        .padding(24)
                        .opacity(amount)
                }
                .allowsHitTesting(false)
        }
    }

    private var swipeGesture: some Gesture {
        DragGesture()
            .onChanged { drag = $0.translation }
            .onEnded { value in
                if abs(value.translation.width) > 120 {
                    let knew = value.translation.width > 0
                    withAnimation(.easeIn(duration: 0.2)) {
                        drag = CGSize(width: knew ? 700 : -700, height: value.translation.height)
                    }
                    Task {
                        try? await Task.sleep(for: .milliseconds(180))
                        grade(knewIt: knew)
                    }
                } else {
                    withAnimation(.spring) { drag = .zero }
                }
            }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark", action: close)
        }
        if let card = current, !finished {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    starredToggle(card)
                } label: {
                    Image(systemName: progress?.isStarred(card.id) == true ? "star.fill" : "star")
                        .foregroundStyle(Theme.star)
                }
                .accessibilityLabel(progress?.isStarred(card.id) == true ? "Unstar card" : "Star card")

                Button {
                    if let set, store.hasTutorAccess(set) { tutorCard = card } else { showPaywall = true }
                } label: {
                    Label("Ask the tutor", systemImage: "sparkles")
                }
            }
        }
    }

    @ViewBuilder
    private var goalToast: some View {
        if showGoalToast {
            Label("Daily goal reached! \(profile.streak)-day streak 🔥", systemImage: "flame.fill")
                .font(.headline)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .glassEffect(.regular.tint(Theme.streak.opacity(0.4)))
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: Actions

    private func buildDeck() {
        guard let set, deck.isEmpty else { return }
        var cards = content.cards(in: set)
        // Locked sets only expose their free preview cards.
        if !store.hasSetAccess(set, content: content) {
            cards = Array(cards.prefix(set.freePreviewCount))
        }
        if let mini = request.miniSetID { cards = cards.filter { $0.miniSetID == mini } }
        switch request.filter {
        case .all: break
        case .starred: cards = cards.filter { progress?.isStarred($0.id) == true }
        case .needsWork: cards = cards.filter { progress?.isMastered($0.id) != true }
        }
        if request.shuffle { cards.shuffle() }
        deck = cards

        // Resume where the student left off for a plain, full-set session.
        if request.filter == .all, request.miniSetID == nil, !request.shuffle,
           let last = progress?.lastIndex, deck.indices.contains(last), last > 0 {
            index = last
        }
    }

    private func ensureProgress() -> SetProgress {
        if let progress { return progress }
        let created = SetProgress(setID: request.setID)
        modelContext.insert(created)
        return created
    }

    private func flip() {
        flipped.toggle()
        flipTick += 1
    }

    private func grade(knewIt: Bool) {
        guard let card = current else { return }
        let record = ensureProgress()
        record.grade(card.id, knewIt: knewIt)
        if record.markStudied(card.id) {
            profile.recordStudiedCard()
            if profile.justReachedGoal {
                profile.justReachedGoal = false
                withAnimation(.spring) { showGoalToast = true }
                Task {
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation { showGoalToast = false }
                }
            }
        }
        if knewIt {
            knownCount += 1
        } else {
            againCount += 1
            // See it once more at the end of this session.
            if !requeued.contains(card.id) {
                requeued.insert(card.id)
                deck.append(card)
            }
        }
        advance()
    }

    private func advance() {
        history.append(index)
        flipped = false
        drag = .zero
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            if index + 1 < deck.count {
                index += 1
            } else {
                finished = true
            }
        }
        if request.filter == .all, request.miniSetID == nil, !request.shuffle {
            ensureProgress().lastIndex = finished ? 0 : index
        }
    }

    private func goBack() {
        guard let previous = history.popLast() else { return }
        flipped = false
        withAnimation(.spring) { index = previous }
    }

    private func starredToggle(_ card: Flashcard) {
        ensureProgress().toggleStar(card.id)
    }

    private func restart() {
        deck.removeAll()
        index = 0
        knownCount = 0
        againCount = 0
        requeued = []
        history = []
        withAnimation { finished = false }
        buildDeck()
        index = 0
    }

    private func reviewMissed() {
        let missed = deck.filter { progress?.isMastered($0.id) != true }
        var unique: [Flashcard] = []
        for card in missed where !unique.contains(card) { unique.append(card) }
        deck = unique.shuffled()
        index = 0
        knownCount = 0
        againCount = 0
        requeued = []
        history = []
        withAnimation { finished = deck.isEmpty }
    }

    private func flushTime() {
        let elapsed = Int(Date.now.timeIntervalSince(sessionStart))
        sessionStart = .now
        guard elapsed > 0, !deck.isEmpty else { return }
        // Cap idle time so a forgotten open session doesn't inflate stats.
        ensureProgress().timeSpentSeconds += min(elapsed, 30 * 60)
    }

    private func close() {
        flushTime()
        dismiss()
    }

    private func miniSetName(_ card: Flashcard) -> String? {
        guard let id = card.miniSetID else { return nil }
        return content.miniSets.first { $0.id == id }?.name(language)
    }
}

#Preview("Study deck") {
    StudyView(request: StudyRequest(setID: "photo"))
        .environment(ContentStore.preview)
        .environment(StoreManager())
        .environment(StudyProfile())
        .modelContainer(for: [SetProgress.self, MockExamRecord.self], inMemory: true)
}

// MARK: - Session summary

struct SessionSummaryView: View {
    @Environment(StudyProfile.self) private var profile
    var known: Int
    var again: Int
    var owned: Bool
    var accent: Color
    var onRestart: () -> Void
    var onReviewMissed: () -> Void
    var onUnlock: () -> Void
    var onDone: () -> Void

    @State private var appeared = false

    private var accuracy: Double {
        let total = known + again
        return total > 0 ? Double(known) / Double(total) : 0
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                ProgressRing(progress: appeared ? accuracy : 0, lineWidth: 16, tint: accent) {
                    VStack(spacing: 2) {
                        Text(accuracy, format: .percent.precision(.fractionLength(0)))
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                        Text("first-time recall").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 190, height: 190)
                .padding(.top, 24)

                Text(headline)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)

                HStack(spacing: 12) {
                    stat("\(known)", "Got it", "checkmark.circle.fill", Theme.success)
                    stat("\(again)", "Again", "arrow.counterclockwise.circle.fill", Theme.streak)
                    stat("\(profile.streak)", "Day streak", "flame.fill", Theme.streak)
                }

                VStack(spacing: 12) {
                    if !owned {
                        Button(action: onUnlock) {
                            Label("Unlock every card in this set", systemImage: "lock.open.fill")
                                .frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.glassProminent)
                    }
                    if again > 0 {
                        Button(action: onReviewMissed) {
                            Label("Review cards that need work", systemImage: "target")
                                .frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.glass)
                    }
                    Button(action: onRestart) {
                        Label("Study again", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.glass)
                    Button("Done", action: onDone)
                        .padding(.top, 4)
                }
                .padding(.horizontal)
            }
            .padding()
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            withAnimation(.spring(duration: 1.0).delay(0.15)) { appeared = true }
        }
    }

    private var headline: String {
        switch accuracy {
        case 0.9...: "Outstanding! You've nailed this deck."
        case 0.7..<0.9: "Great work — nearly there."
        case 0.4..<0.7: "Good session. Keep reviewing the tricky ones."
        default: "Every review builds memory. Go again!"
        }
    }

    private func stat(_ value: String, _ label: LocalizedStringKey, _ icon: String, _ tint: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(tint).font(.title3)
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(.background.secondary, in: .rect(cornerRadius: 16))
    }
}
