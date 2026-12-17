import SwiftUI

// MARK: - Progress ring

struct ProgressRing<Label: View>: View {
    var progress: Double
    var lineWidth: CGFloat = 8
    var tint: Color = Theme.brand
    @ViewBuilder var label: Label

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(duration: 0.8), value: progress)
            label
        }
    }
}

extension ProgressRing where Label == EmptyView {
    init(progress: Double, lineWidth: CGFloat = 8, tint: Color = Theme.brand) {
        self.init(progress: progress, lineWidth: lineWidth, tint: tint) { EmptyView() }
    }
}

// MARK: - Chips

struct Chip: View {
    var text: String
    var systemImage: String?
    var tint: Color = .secondary
    var filled = false

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(filled ? .white : tint)
        .background(filled ? AnyShapeStyle(tint) : AnyShapeStyle(tint.opacity(0.12)), in: .capsule)
    }
}

// MARK: - Streak card

/// Home-screen streak + daily goal widget (native take on StreakWidget.jsx).
struct StreakCard: View {
    @Environment(StudyProfile.self) private var profile

    var body: some View {
        @Bindable var profile = profile
        HStack(spacing: 16) {
            ProgressRing(progress: profile.goalProgress, lineWidth: 9, tint: Theme.streak) {
                Image(systemName: "flame.fill")
                    .font(.title)
                    .foregroundStyle(profile.streak > 0 ? Theme.streak : .secondary)
                    .symbolEffect(.bounce, value: profile.streak)
            }
            .frame(width: 70, height: 70)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(profile.streak, format: .number)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .contentTransition(.numericText())
                    Text("day streak")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Text(profile.goalReachedToday
                     ? "Goal smashed — \(profile.cardsToday) cards today 🎉"
                     : "\(profile.cardsToday) of \(profile.studyGoal) new cards today")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)

            Menu {
                Picker("Daily goal", selection: $profile.studyGoal) {
                    ForEach([5, 10, 15, 20, 30, 50, 100], id: \.self) { n in
                        Text("\(n) cards").tag(n)
                    }
                }
            } label: {
                Label("\(profile.studyGoal)", systemImage: "target")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.glass)
            .accessibilityLabel("Daily goal: \(profile.studyGoal) cards")
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .fill(LinearGradient(colors: [Theme.streak.opacity(0.18), Theme.streak.opacity(0.04)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

// MARK: - Subject tile

struct SubjectTile: View {
    @Environment(\.contentLanguage) private var language
    @Environment(ContentStore.self) private var content
    var subject: Subject
    var setCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: subject.symbol)
                    .font(.title2)
                    .frame(width: 46, height: 46)
                    .background(.white.opacity(0.2), in: .rect(cornerRadius: 14))
                Spacer()
                Text(subject.examBoard)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.white.opacity(0.22), in: .capsule)
            }
            Spacer(minLength: 8)
            if let cover = content.coverCard(for: subject) {
                CardThumbnail(card: cover, accent: subject.color)
                    .frame(maxWidth: 140)
                    .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
            }
            Text(subject.name(language))
                .font(.title3.bold())
                .multilineTextAlignment(.leading)
                .lineLimit(2)
            Text("\(subject.level) · ^[\(setCount) set](inflect: true)")
                .font(.caption.weight(.medium))
                .opacity(0.85)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .background(Theme.gradient(for: subject.color), in: .rect(cornerRadius: Theme.cardRadius))
        .contentShape(.rect(cornerRadius: Theme.cardRadius))
    }
}

// MARK: - Set row

/// A set in a list, with progress and access state.
struct SetRow: View {
    @Environment(\.contentLanguage) private var language
    @Environment(ContentStore.self) private var content
    @Environment(StoreManager.self) private var store
    var set: FlashcardSet
    var progress: SetProgress?

    var body: some View {
        let total = content.cardCount(for: set)
        let studied = progress?.studiedCardIDs.count ?? 0
        let reason = store.accessReason(set, content: content)
        let subject = content.subject(set.subjectID)

        HStack(spacing: 14) {
            CardThumbnail(card: content.coverCard(for: set), accent: subject?.color ?? Theme.brand)
                .frame(width: 86)

            VStack(alignment: .leading, spacing: 4) {
                Text(set.name(language))
                    .font(.headline)
                    .foregroundStyle(.primary)
                HStack(spacing: 6) {
                    Text("^[\(total) card](inflect: true)").font(.caption).foregroundStyle(.secondary)
                    switch reason {
                    case .freeSet: Chip(text: "Free", tint: Theme.success)
                    case .none: Chip(text: "\(set.freePreviewCount) free", systemImage: "lock.fill")
                    default: Chip(text: "Unlocked", systemImage: "checkmark", tint: Theme.success)
                    }
                }
            }
            Spacer(minLength: 0)
            ProgressRing(progress: total > 0 ? Double(studied) / Double(total) : 0, lineWidth: 4,
                         tint: subject?.color ?? Theme.brand) {
                Text("\(total > 0 ? studied * 100 / total : 0)%")
                    .font(.system(size: 9, weight: .bold))
                    .monospacedDigit()
            }
            .frame(width: 36, height: 36)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 18))
        .contentShape(.rect(cornerRadius: 18))
    }
}

// MARK: - Section header

struct SectionHeader: View {
    var title: LocalizedStringKey
    var trailing: String?

    var body: some View {
        HStack {
            Text(title).font(.title3.bold())
            Spacer()
            if let trailing { Text(trailing).font(.subheadline).foregroundStyle(.secondary) }
        }
    }
}

// MARK: - AI unavailable

struct AIUnavailableView: View {
    var message: String

    var body: some View {
        ContentUnavailableView {
            Label("AI tools unavailable", systemImage: "apple.intelligence")
        } description: {
            Text(message)
        }
    }
}

// MARK: - Platform helpers

extension View {
    /// Full-screen cover on iOS/visionOS, sheet on macOS.
    @ViewBuilder
    func immersiveCover<Item: Identifiable, Content: View>(
        item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        #if os(macOS)
        sheet(item: item) { content($0).frame(minWidth: 640, minHeight: 720) }
        #else
        fullScreenCover(item: item, content: content)
        #endif
    }

    @ViewBuilder
    func inlineNavigationTitle() -> some View {
        #if os(macOS)
        self
        #else
        navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
