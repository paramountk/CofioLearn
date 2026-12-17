import Foundation
import Observation

/// Daily goal + streak state. Logic matches the web app's `streak.js`:
/// the streak increments once per day when the goal is reached, and resets
/// to 1 if the previous day was missed. Also keeps a per-day history so we
/// can draw an activity heatmap.
@Observable
final class StudyProfile {
    static let defaultGoal = 10

    var studyGoal: Int { didSet { save() } }
    private(set) var storedStreak: Int
    private(set) var lastGoalDate: String?
    private(set) var cardsTodayStored: Int
    private(set) var cardsDate: String?
    /// Cards studied per day, keyed "yyyy-MM-dd".
    private(set) var history: [String: Int]

    /// Set when the goal was just reached, so the UI can celebrate once.
    var justReachedGoal = false

    private let defaults: UserDefaults
    private let key = "studyProfile.v1"

    private struct Stored: Codable {
        var studyGoal: Int
        var streak: Int
        var lastGoalDate: String?
        var cardsToday: Int
        var cardsDate: String?
        var history: [String: Int]
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        studyGoal = stored?.studyGoal ?? Self.defaultGoal
        storedStreak = stored?.streak ?? 0
        lastGoalDate = stored?.lastGoalDate
        cardsTodayStored = stored?.cardsToday ?? 0
        cardsDate = stored?.cardsDate
        history = stored?.history ?? [:]
    }

    // MARK: Derived values

    /// The streak shown to the user: alive only if the goal was met today or yesterday.
    var streak: Int {
        let today = Self.dayString()
        let yesterday = Self.dayString(.now.addingTimeInterval(-86_400))
        return (lastGoalDate == today || lastGoalDate == yesterday) ? storedStreak : 0
    }

    var cardsToday: Int { cardsDate == Self.dayString() ? cardsTodayStored : 0 }
    var goalProgress: Double { min(1, Double(cardsToday) / Double(max(studyGoal, 1))) }
    var goalReachedToday: Bool { cardsToday >= studyGoal }

    func count(on date: Date) -> Int { history[Self.dayString(date)] ?? 0 }

    // MARK: Mutations

    /// Call once for each *newly* studied card.
    func recordStudiedCard() {
        let today = Self.dayString()
        let yesterday = Self.dayString(.now.addingTimeInterval(-86_400))
        var count = cardsDate == today ? cardsTodayStored : 0
        count += 1

        if count >= studyGoal && lastGoalDate != today {
            storedStreak = lastGoalDate == yesterday ? storedStreak + 1 : 1
            lastGoalDate = today
            justReachedGoal = true
        }
        cardsTodayStored = count
        cardsDate = today
        history[today, default: 0] += 1
        save()
    }

    func reset() {
        storedStreak = 0
        lastGoalDate = nil
        cardsTodayStored = 0
        cardsDate = nil
        history = [:]
        save()
    }

    private func save() {
        let stored = Stored(studyGoal: studyGoal, streak: storedStreak, lastGoalDate: lastGoalDate,
                            cardsToday: cardsTodayStored, cardsDate: cardsDate, history: history)
        if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: key) }
    }

    static func dayString(_ date: Date = .now) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
