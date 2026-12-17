import SwiftUI
import SwiftData

/// Set overview: study modes, mini-sets, card list, and unlock options.
struct SetDetailView: View {
    @Environment(ContentStore.self) private var content
    @Environment(StoreManager.self) private var store
    @Environment(\.contentLanguage) private var language
    @Query private var progressRecords: [SetProgress]

    let set: FlashcardSet

    @State private var studyRequest: StudyRequest?
    @State private var showPaywall = false

    init(set: FlashcardSet) {
        self.set = set
        let id = set.id
        _progressRecords = Query(filter: #Predicate<SetProgress> { $0.setID == id })
    }

    private var progress: SetProgress? { progressRecords.first }
    private var subject: Subject? { content.subject(set.subjectID) }
    private var accent: Color { subject?.color ?? Theme.brand }
    private var cards: [Flashcard] { content.cards(in: set) }
    private var owned: Bool { store.hasSetAccess(set, content: content) }
    private var purchased: Bool { store.hasPurchasedAccess(set) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                studyModes
                if !content.miniSets(in: set).isEmpty { miniSetsSection }
                if !purchased { unlockPanel }
                cardList
            }
            .padding()
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(set.name(language))
        .inlineNavigationTitle()
        .immersiveCover(item: $studyRequest) { StudyView(request: $0) }
        .sheet(isPresented: $showPaywall) { PaywallView(set: set) }
    }

    // MARK: Hero

    private var hero: some View {
        let studied = progress?.studiedCardIDs.count ?? 0
        let mastered = progress?.masteredCardIDs.count ?? 0
        let total = max(cards.count, 1)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                if let subject {
                    Chip(text: subject.examBoard, tint: .white, filled: false)
                    Text(subject.name(language)).font(.subheadline.weight(.medium)).opacity(0.9)
                }
                Spacer()
                if let reason = store.accessReason(set, content: content) {
                    Label(String(localized: reason.label), systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.bold))
                }
            }
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(set.name(language)).font(.largeTitle.bold())
                    if let folder = content.folder(set.folderID) {
                        Label(folder.name(language), systemImage: folder.symbol).font(.headline).opacity(0.85)
                    }
                }
                Spacer(minLength: 0)
                CardThumbnail(card: content.coverCard(for: set), accent: accent)
                    .frame(width: 110)
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                    .rotationEffect(.degrees(-4))
            }
            if !set.summary.isEmpty { Text(set.summary(language)).font(.callout).opacity(0.9) }

            HStack(spacing: 18) {
                ProgressRing(progress: Double(studied) / Double(total), lineWidth: 7, tint: .white) {
                    Text("\(Int(Double(studied) / Double(total) * 100))%")
                        .font(.caption.bold())
                }
                .frame(width: 58, height: 58)
                heroStat("\(cards.count)", "cards")
                heroStat("\(studied)", "studied")
                heroStat("\(mastered)", "mastered")
            }
            .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.gradient(for: accent), in: .rect(cornerRadius: 26))
    }

    private func heroStat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).opacity(0.85)
        }
    }

    // MARK: Study modes

    private var studyModes: some View {
        let starred = progress?.starredCardIDs.count ?? 0
        let needsWork = cards.filter { progress?.isMastered($0.id) != true }.count
        let resuming = (progress?.lastIndex ?? 0) > 0

        return VStack(spacing: 12) {
            Button {
                studyRequest = StudyRequest(setID: set.id)
            } label: {
                Label(owned ? (resuming ? "Continue studying" : "Start studying")
                            : "Try \(set.freePreviewCount) free cards",
                      systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.glassProminent)
            .tint(accent)

            if owned {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        modeButton("Shuffle", "shuffle", enabled: true) {
                            studyRequest = StudyRequest(setID: set.id, shuffle: true)
                        }
                        modeButton("Starred (\(starred))", "star.fill", enabled: starred > 0) {
                            studyRequest = StudyRequest(setID: set.id, shuffle: true, filter: .starred)
                        }
                        modeButton("Needs work (\(needsWork))", "target", enabled: needsWork > 0) {
                            studyRequest = StudyRequest(setID: set.id, shuffle: true, filter: .needsWork)
                        }
                    }
                }
            }
        }
    }

    private func modeButton(_ title: String, _ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.headline)
                Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.glass)
        .disabled(!enabled)
    }

    // MARK: Mini-sets

    private var miniSetsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Mini-sets")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(content.miniSets(in: set)) { mini in
                        let miniCards = cards.filter { $0.miniSetID == mini.id }
                        let done = miniCards.filter { progress?.isMastered($0.id) == true }.count
                        Button {
                            studyRequest = StudyRequest(setID: set.id, miniSetID: mini.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: "square.stack.fill")
                                    .font(.title3)
                                    .foregroundStyle(accent)
                                Text(mini.name(language)).font(.headline).lineLimit(2)
                                Text("\(miniCards.count) cards · \(done) mastered")
                                    .font(.caption).foregroundStyle(.secondary)
                                ProgressView(value: Double(done), total: Double(max(miniCards.count, 1)))
                                    .tint(accent)
                            }
                            .padding(14)
                            .frame(width: 180, alignment: .leading)
                            .background(.background.secondary, in: .rect(cornerRadius: 18))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    // MARK: Unlock

    private var unlockPanel: some View {
        HStack(spacing: 14) {
            Image(systemName: "lock.open.fill")
                .font(.title2)
                .foregroundStyle(Theme.brand)
            VStack(alignment: .leading, spacing: 2) {
                Text(content.isFreeSet(set) ? "This set is free!" : "Unlock all \(cards.count) cards")
                    .font(.headline)
                Text(content.isFreeSet(set)
                     ? "Unlock the rest of the folder or subject to keep going."
                     : "From \(store.price(for: ProductID.set(set), fallback: set.price)) — or get the whole folder or subject.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Unlock") { showPaywall = true }
                .buttonStyle(.glassProminent)
        }
        .surface()
    }

    // MARK: Card list

    private var cardList: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Cards", trailing: owned ? nil : "\(set.freePreviewCount) free")
            ForEach(Array(cards.enumerated()), id: \.element.id) { offset, card in
                let locked = !owned && offset >= set.freePreviewCount
                HStack(alignment: .center, spacing: 12) {
                    Text("\(offset + 1)")
                        .font(.caption.bold())
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 24)
                    if card.isImageCard {
                        // Locked image cards are never downloaded — just a placeholder.
                        Group {
                            if locked {
                                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                                    .aspectRatio(CardMetrics.aspectRatio, contentMode: .fit)
                            } else {
                                CardThumbnail(card: card, accent: accent)
                            }
                        }
                        .frame(width: 96)
                        Text("Question \(card.number)")
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(card.question.text?(language) ?? "")
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .blur(radius: locked ? 5 : 0)
                    }
                    if locked {
                        Image(systemName: "lock.fill").foregroundStyle(.secondary)
                    } else if progress?.isMastered(card.id) == true {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                    } else if progress?.isStarred(card.id) == true {
                        Image(systemName: "star.fill").foregroundStyle(Theme.star)
                    }
                }
                .padding(12)
                .background(.background.secondary, in: .rect(cornerRadius: 14))
                .accessibilityLabel(locked ? Text("Locked card \(offset + 1)") : Text(card.question.text?(language) ?? ""))
            }
        }
    }
}

#Preview {
    NavigationStack {
        SetDetailView(set: SampleContent.sets[0])
    }
    .environment(ContentStore.preview)
    .environment(StoreManager())
    .environment(StudyProfile())
    .environment(AdminService())
    .modelContainer(for: [SetProgress.self, MockExamRecord.self], inMemory: true)
}
