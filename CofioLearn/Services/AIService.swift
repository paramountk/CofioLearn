import Foundation
import FoundationModels
import Observation

// MARK: - Availability

/// Friendly wrapper around the on-device model's availability.
enum AIStatus: Equatable {
    case ready
    case unavailable(String)

    static var current: AIStatus {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .ready
        case .unavailable(.deviceNotEligible):
            return .unavailable("This device doesn't support Apple Intelligence, which powers the AI study tools.")
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable("Turn on Apple Intelligence in Settings to use the AI study tools.")
        case .unavailable(.modelNotReady):
            return .unavailable("The AI model is still downloading. Please try again shortly.")
        case .unavailable:
            return .unavailable("The AI study tools aren't available right now.")
        }
    }
}

// MARK: - Structured outputs

@Generable
enum SegmentKind: String, Codable {
    case keep, add, remove
}

@Generable
struct AnswerSegment: Codable, Hashable {
    @Guide(description: "A run of text from the corrected answer")
    var text: String
    @Guide(description: "keep = the student's original words, add = words the examiner adds, remove = words that should be deleted")
    var kind: SegmentKind
}

/// Answer Builder result (ported from the web app's JSON schema).
@Generable
struct MarkResult: Codable {
    @Guide(description: "Integer marks the student's answer earns")
    var marksAwarded: Int
    @Guide(description: "Total marks available for the question")
    var marksTotal: Int
    @Guide(description: "One or two sentences explaining how the mark was reached")
    var markNotes: String
    @Guide(description: "Genuine strengths in the answer", .count(1...4))
    var whatWentWell: [String]
    @Guide(description: "What is missing or wrong, needed for full marks", .count(1...4))
    var evenBetterIf: [String]
    @Guide(description: "The student's answer rebuilt with corrections, as ordered segments")
    var correctedAnswer: [AnswerSegment]
}

@Generable
struct MockQuestion: Codable, Hashable {
    @Guide(description: "The exam question text, in GCSE style")
    var question: String
    @Guide(description: "Marks available", .range(1...9))
    var marks: Int
    @Guide(description: "A concise full-mark model answer")
    var modelAnswer: String
    @Guide(description: "Short mark scheme: the creditworthy points, one per mark")
    var markScheme: String
}

@Generable
struct MockPaper: Codable {
    @Guide(description: "A short paper title, e.g. 'Biology Unit 1 – Higher Tier Mock'")
    var title: String
    @Guide(description: "The questions in the paper")
    var questions: [MockQuestion]

    var totalMarks: Int { questions.reduce(0) { $0 + $1.marks } }
}

@Generable
struct QuestionGrade: Codable, Hashable {
    @Guide(description: "Integer marks awarded, never more than available")
    var marksAwarded: Int
    @Guide(description: "One or two sentences of examiner feedback")
    var feedback: String
}

// MARK: - Errors

enum AIError: LocalizedError {
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let message): message
        }
    }
}

// MARK: - Service

/// Stateless helpers for one-shot generation tasks.
enum AIService {
    private static func session(instructions: String) throws -> LanguageModelSession {
        if case .unavailable(let message) = AIStatus.current { throw AIError.unavailable(message) }
        return LanguageModelSession(instructions: instructions)
    }

    /// Builds a compact text block of flashcards to ground the model.
    static func grounding(from cards: [Flashcard], language: AppLanguage, limit: Int = 14) async -> String {
        var lines: [String] = []
        for card in cards.prefix(limit) {
            let (q, a) = await CardTextReader.shared.text(for: card, language: language)
            if !q.isEmpty || !a.isEmpty { lines.append("Q: \(q)\nA: \(a)") }
        }
        return lines.joined(separator: "\n\n")
    }

    /// Answer Builder: mark a student's answer as a GCSE examiner would.
    static func markAnswer(question: String, answer: String, marks: Int?, flashcards: String) async throws -> MarkResult {
        let session = try session(instructions: """
            You are an experienced, fair GCSE examiner (WJEC, AQA, Edexcel). You mark student answers \
            precisely, explain your reasoning briefly, and give constructive, encouraging feedback.
            """)
        let groundingText = flashcards.isEmpty
            ? "No flashcards are available for this topic. Use standard GCSE syllabus knowledge."
            : "Base your marking and corrections SOLELY on these revision flashcards. Do not add facts they don't support:\n\(flashcards)"
        let marksText = marks.map { "The question is worth \($0) marks." }
            ?? "Estimate the marks available as a GCSE examiner would."

        let prompt = """
            \(groundingText)

            Question: \(question)
            Student's answer: \(answer)
            \(marksText)

            Mark the answer, give what went well and even better if points, and rebuild the student's \
            own answer with your corrections applied as keep/add/remove segments.
            """
        return try await session.respond(to: prompt, generating: MarkResult.self).content
    }

    /// Mock Exams: generate a paper grounded in the selected flashcards.
    static func generatePaper(subjectName: String, tier: String, minutes: Int?, flashcards: String) async throws -> MockPaper {
        let session = try session(instructions: """
            You are an experienced GCSE examiner who writes realistic, well-balanced mock exam papers \
            with clear mark schemes. Only test content covered by the supplied revision flashcards.
            """)
        let questionCount = minutes.map { max(4, min(8, $0 / 8)) } ?? 6
        let prompt = """
            Write a GCSE \(subjectName) mock paper at \(tier.lowercased()) tier difficulty.
            Time allowed: \(minutes.map { "\($0) minutes" } ?? "untimed").
            Write exactly \(questionCount) questions mixing short recall (1–2 marks) and longer \
            explain/describe questions (3–6 marks).

            Revision flashcards to base the questions on:
            \(flashcards)
            """
        return try await session.respond(to: prompt, generating: MockPaper.self).content
    }

    /// Mock Exams: grade one answer against its mark scheme.
    static func grade(question: MockQuestion, answer: String) async throws -> QuestionGrade {
        guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return QuestionGrade(marksAwarded: 0, feedback: "No answer given.")
        }
        let session = try session(instructions: "You are a fair GCSE examiner. Award marks strictly by the mark scheme.")
        let prompt = """
            Question (\(question.marks) marks): \(question.question)
            Mark scheme: \(question.markScheme)
            Model answer: \(question.modelAnswer)
            Student's answer: \(answer)
            """
        var grade = try await session.respond(to: prompt, generating: QuestionGrade.self).content
        grade.marksAwarded = min(max(0, grade.marksAwarded), question.marks)
        return grade
    }
}

// MARK: - Tutor chat

struct ChatMessage: Identifiable, Hashable {
    enum Role { case student, tutor }
    let id = UUID()
    let role: Role
    var text: String
}

/// A multi-turn tutor conversation about a single flashcard
/// (ported from the Base44 `flashcard_tutor` agent).
@Observable
final class TutorChat {
    private(set) var messages: [ChatMessage] = []
    private(set) var isResponding = false
    private(set) var error: String?
    private var session: LanguageModelSession?

    let suggestions = [
        "Explain this more simply",
        "Give me an example",
        "How would this come up in an exam?",
        "Quiz me on this",
    ]

    func start(card: Flashcard, setName: String, language: AppLanguage) async {
        guard session == nil else { return }
        if case .unavailable(let message) = AIStatus.current {
            error = message
            return
        }
        let (q, a) = await CardTextReader.shared.text(for: card, language: language)
        let cardText = q.isEmpty && a.isEmpty
            ? "The card is an image that couldn't be read. Ask the student to describe it."
            : "Question side: \(q)\nAnswer side: \(a)"

        session = LanguageModelSession(instructions: """
            You are Cofio, a friendly, encouraging GCSE tutor (WJEC/AQA/Edexcel). The student is revising \
            the set "\(setName)" and is looking at this flashcard:
            \(cardText)

            Help them understand it: explain concepts simply, give short examples, clarify terms and \
            connect the card to exam technique. Keep replies concise (3–6 short paragraphs or bullets). \
            Never invent content beyond the card or the standard GCSE syllabus. \
            Reply in the same language the student writes in (English or Welsh).
            """)
        await send("Briefly explain the key idea this flashcard is testing.", showAsStudent: false)
    }

    func send(_ text: String, showAsStudent: Bool = true) async {
        guard let session, !isResponding else { return }
        if showAsStudent { messages.append(ChatMessage(role: .student, text: text)) }
        messages.append(ChatMessage(role: .tutor, text: ""))
        let index = messages.count - 1
        isResponding = true
        error = nil
        defer { isResponding = false }
        do {
            for try await snapshot in session.streamResponse(to: text) {
                messages[index].text = snapshot.content
            }
        } catch {
            messages.remove(at: index)
            self.error = "The tutor couldn't respond. \(error.localizedDescription)"
        }
    }
}
