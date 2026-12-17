import Foundation
import SwiftData

/// Per-set study progress (replaces the Base44 `StudyProgress` entity).
@Model
final class SetProgress {
    @Attribute(.unique) var setID: String
    var lastIndex: Int
    var studiedCardIDs: [String]
    var starredCardIDs: [String]
    var masteredCardIDs: [String]
    /// Spaced-repetition confidence per card: 0 = needs work … 4 = solid.
    var confidence: [String: Int]
    var timeSpentSeconds: Int
    var updatedAt: Date

    init(setID: String) {
        self.setID = setID
        self.lastIndex = 0
        self.studiedCardIDs = []
        self.starredCardIDs = []
        self.masteredCardIDs = []
        self.confidence = [:]
        self.timeSpentSeconds = 0
        self.updatedAt = .now
    }

    func isStarred(_ id: String) -> Bool { starredCardIDs.contains(id) }
    func isMastered(_ id: String) -> Bool { masteredCardIDs.contains(id) }

    /// Marks a card as studied. Returns `true` if it was new (counts toward the daily goal).
    @discardableResult
    func markStudied(_ id: String) -> Bool {
        updatedAt = .now
        guard !studiedCardIDs.contains(id) else { return false }
        studiedCardIDs.append(id)
        return true
    }

    func toggleStar(_ id: String) {
        if let i = starredCardIDs.firstIndex(of: id) { starredCardIDs.remove(at: i) } else { starredCardIDs.append(id) }
        updatedAt = .now
    }

    func setMastered(_ id: String, _ mastered: Bool) {
        masteredCardIDs.removeAll { $0 == id }
        if mastered { masteredCardIDs.append(id) }
        updatedAt = .now
    }

    /// Records a swipe grade and keeps the "mastered" list in sync with it.
    func grade(_ id: String, knewIt: Bool) {
        let current = confidence[id] ?? 1
        let next = knewIt ? min(4, current + 1) : 0
        confidence[id] = next
        setMastered(id, next >= 3)
    }
}

/// A completed or in-progress AI mock exam (replaces `MockExamSession`).
@Model
final class MockExamRecord {
    var subjectID: String
    var title: String
    var tier: String
    var createdAt: Date
    var scoreAwarded: Int
    var scoreTotal: Int
    var completed: Bool
    /// JSON-encoded `MockPaper` + answers + feedback.
    var payload: Data

    init(subjectID: String, title: String, tier: String, scoreTotal: Int, payload: Data) {
        self.subjectID = subjectID
        self.title = title
        self.tier = tier
        self.createdAt = .now
        self.scoreAwarded = 0
        self.scoreTotal = scoreTotal
        self.completed = false
        self.payload = payload
    }

    var percentage: Double {
        scoreTotal > 0 ? Double(scoreAwarded) / Double(scoreTotal) : 0
    }
}
