import Foundation
import Vision

/// Turns a flashcard into plain text the on-device language model can reason
/// about. Text cards are returned directly; uploaded PNG cards are read with
/// Vision OCR (via `CardImageStore`) and cached.
final class CardTextReader {
    static let shared = CardTextReader()

    private var cache: [String: String] = [:]

    func text(for card: Flashcard, side: CardSide, language: AppLanguage) async -> String {
        let face = card.face(side)
        if let text = face.text?(language), !text.isEmpty { return text }
        guard face.image != nil else { return "" }

        let key = "\(card.id)-\(card.version)-\(side.rawValue)-\(language.rawValue)"
        if let cached = cache[key] { return cached }
        guard let data = await CardImageStore.shared.data(for: card, side: side, language: language) else { return "" }

        do {
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let observations = try await request.perform(on: data)
            let text = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            cache[key] = text
            return text
        } catch {
            return ""
        }
    }

    /// Question/answer text pair for a card.
    func text(for card: Flashcard, language: AppLanguage) async -> (question: String, answer: String) {
        let q = await text(for: card, side: .question, language: language)
        let a = await text(for: card, side: .answer, language: language)
        return (q, a)
    }
}
