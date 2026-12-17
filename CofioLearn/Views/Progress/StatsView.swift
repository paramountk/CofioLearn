import SwiftUI
import SwiftData
import Charts

/// Progress dashboard (replaces Progress.jsx): totals, activity heatmap,
/// per-set chart and breakdown.
struct StatsView: View {
    @Environment(ContentStore.self) private var content
    @Environment(StudyProfile.self) private var profile
    @Environment(\.contentLanguage) private var language
    @Query private var progress: [SetProgress]
    @Query(sort: \MockExamRecord.createdAt, order: .reverse) private var exams: [MockExamRecord]

    private struct SetStat: Identifiable {
        let set: FlashcardSet
        let color: Color
        let total: Int
        let studied: Int
        let mastered: Int
        let seconds: Int
        var id: String { self.set.id }
        var pct: Double { total > 0 ? Double(studied) / Double(total) : 0 }
    }

    private var stats: [SetStat] {
        progress.compactMap { p in
            guard let set = content.set(p.setID) else { return nil }
            return SetStat(set: set, color: content.subject(set.subjectID)?.color ?? Theme.brand,
                           total: content.cardCount(for: set), studied: p.studiedCardIDs.count,
                           mastered: p.masteredCardIDs.count, seconds: p.timeSpentSeconds)
        }
        .sorted { $0.pct > $1.pct }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    totals
                    ActivityHeatmap()
                        .surface()
                    if !stats.isEmpty { chart }
                    if !exams.isEmpty { examHistory }
                    if stats.isEmpty {
                        ContentUnavailableView("No progress yet", systemImage: "chart.bar.xaxis",
                                               description: Text("Study a set and your progress will appear here."))
                    }
                }
                .padding()
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Progress")
        }
    }

    private var totals: some View {
        let studied = stats.reduce(0) { $0 + $1.studied }
        let mastered = stats.reduce(0) { $0 + $1.mastered }
        let seconds = stats.reduce(0) { $0 + $1.seconds }
        let starred = progress.reduce(0) { $0 + $1.starredCardIDs.count }

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            tile("\(profile.streak)", "Day streak", "flame.fill", Theme.streak)
            tile("\(studied)", "Cards studied", "rectangle.stack.fill", Theme.brand)
            tile("\(mastered)", "Mastered", "checkmark.seal.fill", Theme.success)
            tile("\(starred)", "Starred", "star.fill", Theme.star)
            tile(formatDuration(seconds), "Revision time", "clock.fill", .purple)
            tile("\(stats.filter { $0.pct >= 1 }.count)", "Sets completed", "trophy.fill", .orange)
        }
    }

    private func tile(_ value: String, _ label: LocalizedStringKey, _ icon: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).foregroundStyle(tint).font(.title3)
            Text(value).font(.title.bold()).monospacedDigit().contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 14)
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "By set")
            Chart(stats) { stat in
                BarMark(x: .value("Studied", stat.pct * 100), y: .value("Set", stat.set.name(language)))
                    .foregroundStyle(stat.color.gradient)
                    .cornerRadius(6)
                    .annotation(position: .trailing) {
                        Text("\(Int(stat.pct * 100))%").font(.caption2.bold()).foregroundStyle(.secondary)
                    }
            }
            .chartXScale(domain: 0...110)
            .chartXAxis(.hidden)
            .frame(height: CGFloat(stats.count) * 44 + 20)

            ForEach(stats) { stat in
                HStack {
                    Circle().fill(stat.color).frame(width: 8, height: 8)
                    Text(stat.set.name(language)).font(.subheadline)
                    Spacer()
                    Text("\(stat.studied)/\(stat.total) · \(stat.mastered) mastered · \(formatDuration(stat.seconds))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .surface()
    }

    private var examHistory: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Mock exams")
            ForEach(exams.prefix(5)) { exam in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(exam.title).font(.subheadline.weight(.semibold))
                        Text(exam.createdAt, style: .date).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if exam.completed {
                        Text("\(exam.scoreAwarded)/\(exam.scoreTotal)").font(.headline).monospacedDigit()
                    } else {
                        Chip(text: "In progress")
                    }
                }
            }
        }
        .surface()
    }
}

/// GitHub-style 12-week grid of cards studied per day.
struct ActivityHeatmap: View {
    @Environment(StudyProfile.self) private var profile
    private let weeks = 12

    private var days: [[Date]] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today) - 1
        guard let start = calendar.date(byAdding: .day, value: -(weeks - 1) * 7 - weekday, to: today) else { return [] }
        return (0..<weeks).map { w in
            (0..<7).compactMap { d in
                calendar.date(byAdding: .day, value: w * 7 + d, to: start).flatMap { $0 <= today ? $0 : nil }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Activity").font(.title3.bold())
                Spacer()
                Text("Last \(weeks) weeks").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 4) {
                ForEach(days.indices, id: \.self) { w in
                    VStack(spacing: 4) {
                        ForEach(days[w], id: \.self) { day in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(color(for: profile.count(on: day)))
                                .aspectRatio(1, contentMode: .fit)
                                .accessibilityLabel(Text("\(day.formatted(date: .abbreviated, time: .omitted)): \(profile.count(on: day)) cards"))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
            HStack(spacing: 4) {
                Spacer()
                Text("Less").font(.caption2).foregroundStyle(.secondary)
                ForEach([0, 3, 8, 15, 30], id: \.self) { n in
                    RoundedRectangle(cornerRadius: 3).fill(color(for: n)).frame(width: 12, height: 12)
                }
                Text("More").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func color(for count: Int) -> Color {
        switch count {
        case 0: Color.secondary.opacity(0.12)
        case 1..<5: Theme.success.opacity(0.35)
        case 5..<12: Theme.success.opacity(0.55)
        case 12..<25: Theme.success.opacity(0.75)
        default: Theme.success
        }
    }
}
