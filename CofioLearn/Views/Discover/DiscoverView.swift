import SwiftUI
import SwiftData
import StoreKit

/// Navigation destinations within the browse flow.
enum BrowseRoute: Hashable {
    case subject(Subject)
    case sets(subject: Subject, folder: Folder?)
    case set(FlashcardSet)
}

/// Home tab: greeting, streak, continue studying, and the subject catalogue.
struct DiscoverView: View {
    @Environment(ContentStore.self) private var content
    @Environment(StoreManager.self) private var store
    @Environment(\.contentLanguage) private var language
    @Query(sort: \SetProgress.updatedAt, order: .reverse) private var recent: [SetProgress]

    @State private var path: [BrowseRoute] = []
    @State private var search = ""
    @State private var board: String?
    @State private var studyRequest: StudyRequest?
    @State private var showAllAccess = false

    private var visibleSubjects: [Subject] {
        content.subjects.filter { subject in
            (board == nil || subject.examBoard == board) &&
            (search.isEmpty || [subject.name.en, subject.name.cy ?? "", subject.examBoard, subject.summary.en]
                .joined(separator: " ").localizedCaseInsensitiveContains(search))
        }
        .sorted { ($0.order, $0.name(language)) < ($1.order, $1.name(language)) }
    }

    private var matchingSets: [FlashcardSet] {
        guard !search.isEmpty else { return [] }
        return content.sets.filter {
            [$0.name.en, $0.name.cy ?? "", $0.summary.en]
                .joined(separator: " ").localizedCaseInsensitiveContains(search)
        }
    }

    private var continueSets: [(FlashcardSet, SetProgress)] {
        recent.prefix(6).compactMap { p in content.set(p.setID).map { ($0, p) } }
    }

    /// Shown instead of a blank page when nothing could be loaded — no
    /// network, CloudKit schema not deployed yet, or no subjects created.
    private var emptyCatalogue: some View {
        ContentUnavailableView {
            Label(content.loadError == nil ? "No subjects yet" : "Couldn't load subjects",
                  systemImage: content.loadError == nil ? "books.vertical" : "icloud.slash")
        } description: {
            Text(content.loadError ?? String(localized: "Subjects added in the Admin tab will appear here."))
        } actions: {
            Button("Try again") { Task { await content.load() } }
                .buttonStyle(.glassProminent)
        }
        .padding(.vertical, 40)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if search.isEmpty {
                        greeting
                        StreakCard()
                        if !continueSets.isEmpty { continueSection }
                        if !store.hasAllAccess { allAccessBanner }
                    }
                    if !matchingSets.isEmpty { searchResults }
                    if content.subjects.isEmpty && !content.isLoading {
                        emptyCatalogue
                    } else {
                        subjectsSection
                    }
                }
                .padding()
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Discover")
            .searchable(text: $search, prompt: "Subjects, sets and topics")
            .refreshable { await content.load() }
            .navigationDestination(for: BrowseRoute.self) { route in
                switch route {
                case .subject(let subject): SubjectView(subject: subject)
                case .sets(let subject, let folder): SetListView(subject: subject, folder: folder)
                case .set(let set): SetDetailView(set: set)
                }
            }
        }
        .immersiveCover(item: $studyRequest) { StudyView(request: $0) }
        .sheet(isPresented: $showAllAccess) { AllAccessView() }
    }

    // MARK: Sections

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(welshGreeting)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.brand)
            Text("Master your GCSEs,\none card at a time.")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
        }
    }

    /// A little Welsh flavour: "Good morning / afternoon / evening".
    private var welshGreeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Bore da! ☀️"
        case 12..<18: "Prynhawn da! 👋"
        default: "Noswaith dda! 🌙"
        }
    }

    private var continueSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Continue studying")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(continueSets, id: \.0.id) { set, progress in
                        ContinueCard(set: set, progress: progress) {
                            studyRequest = StudyRequest(setID: set.id)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    private var allAccessBanner: some View {
        Button { showAllAccess = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "crown.fill")
                    .font(.title2)
                    .frame(width: 50, height: 50)
                    .background(.white.opacity(0.2), in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 2) {
                    Text("All-Access").font(.headline)
                    Text("Every subject, the AI tutor, Answer Builder and Mock Exams.")
                        .font(.caption)
                        .opacity(0.85)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(Theme.heroGradient, in: .rect(cornerRadius: Theme.cardRadius))
        }
        .buttonStyle(.plain)
    }

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Sets", trailing: "\(matchingSets.count)")
            ForEach(matchingSets) { set in
                NavigationLink(value: BrowseRoute.set(set)) { SetRow(set: set, progress: recent.first { $0.setID == set.id }) }
                    .buttonStyle(.plain)
            }
        }
    }

    private var subjectsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Subjects")
            if content.examBoards.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        boardChip(nil, "All boards")
                        ForEach(content.examBoards, id: \.self) { boardChip($0, $0) }
                    }
                }
            }
            if visibleSubjects.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 14) {
                    ForEach(visibleSubjects) { subject in
                        NavigationLink(value: BrowseRoute.subject(subject)) {
                            SubjectTile(subject: subject, setCount: content.setCount(for: subject))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func boardChip(_ value: String?, _ label: String) -> some View {
        Button(label) { withAnimation(.snappy) { board = value } }
            .buttonStyle(.glass(board == value ? .regular.tint(Theme.brand.opacity(0.5)) : .regular))
            .font(.subheadline.weight(.medium))
    }
}

/// Compact card for the "Continue studying" carousel.
private struct ContinueCard: View {
    @Environment(ContentStore.self) private var content
    @Environment(\.contentLanguage) private var language
    var set: FlashcardSet
    var progress: SetProgress
    var action: () -> Void

    var body: some View {
        let total = max(content.cardCount(for: set), 1)
        let pct = Double(progress.studiedCardIDs.count) / Double(total)
        let color = content.subject(set.subjectID)?.color ?? Theme.brand

        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    ProgressRing(progress: pct, lineWidth: 5, tint: color)
                        .frame(width: 34, height: 34)
                    Spacer()
                    Image(systemName: "play.fill")
                        .font(.caption)
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(color, in: .circle)
                }
                Text(set.name(language))
                    .font(.headline)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                Text("\(Int(pct * 100))% studied")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(width: 180)
            .background(.background.secondary, in: .rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }
}

/// All-Access subscription sheet using StoreKit's built-in merchandising view.
struct AllAccessView: View {
    var body: some View {
        SubscriptionStoreView(productIDs: [ProductID.allAccess]) {
            VStack(spacing: 14) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.white)
                Text("CofioLearn All-Access")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 8) {
                    Label("Every flashcard set, every subject", systemImage: "rectangle.stack.fill")
                    Label("AI tutor on every card", systemImage: "sparkles")
                    Label("Answer Builder marking", systemImage: "wand.and.stars")
                    Label("Unlimited AI mock exams", systemImage: "graduationcap.fill")
                }
                .foregroundStyle(.white.opacity(0.92))
                .font(.headline)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.heroGradient)
        }
        .storeButton(.visible, for: .restorePurchases)
        .subscriptionStoreControlStyle(.prominentPicker)
    }
}
