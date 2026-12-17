import SwiftUI

// MARK: - Language

/// Content language. Every name has an English base plus an optional Welsh
/// variant that falls back to English; `Bilingual` models that directly.
enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case english = "en"
    case welsh = "cy"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .english: "English"
        case .welsh: "Cymraeg"
        }
    }

    var flag: String {
        switch self {
        case .english: "🇬🇧"
        case .welsh: "🏴󠁧󠁢󠁷󠁬󠁳󠁿"
        }
    }
}

extension EnvironmentValues {
    /// The language used to resolve bilingual course content.
    @Entry var contentLanguage: AppLanguage = .english
}

/// A string with an English base and an optional Welsh translation.
struct Bilingual: Hashable, Codable, ExpressibleByStringLiteral {
    var en: String
    var cy: String?

    init(_ en: String, cy: String? = nil) {
        self.en = en
        self.cy = cy
    }

    init(stringLiteral value: String) {
        self.en = value
        self.cy = nil
    }

    /// Resolves to the requested language, falling back to English.
    func callAsFunction(_ language: AppLanguage) -> String {
        if language == .welsh, let cy, !cy.isEmpty { return cy }
        return en
    }

    var isEmpty: Bool { en.isEmpty }
}

// MARK: - Course content

/// Uploaded card artwork is 1000 × 705 px (landscape).
enum CardMetrics {
    static let pixelWidth = 1000
    static let pixelHeight = 705
    static let aspectRatio: CGFloat = 1000.0 / 705.0
}

/// A GCSE subject, e.g. "Science Double Award" (WJEC).
struct Subject: Identifiable, Hashable, Codable {
    var id: String
    var name: Bilingual
    var examBoard: String
    var level: String = "GCSE"
    var summary: Bilingual = ""
    var colorHex: String = "#475569"
    var symbol: String = "book.closed.fill"
    /// One-off price (GBP) to unlock every set in the subject.
    var price: Double = 6.99
    var order: Int = 0
    /// The card shown as this subject's thumbnail (falls back to the first card).
    var coverCardID: String?

    var color: Color { Color(hex: colorHex) }
}

/// A folder within a subject (e.g. "Biology" inside Double Award). Also a
/// purchasable tier. Named `Folder` to avoid the Objective-C `Category` type.
struct Folder: Identifiable, Hashable, Codable {
    var id: String
    var subjectID: String
    var name: Bilingual
    var order: Int = 0
    var symbol: String = "folder.fill"
    /// One-off price (GBP) to unlock every set in the folder.
    var price: Double = 4.99
}

/// A purchasable deck of flashcards.
struct FlashcardSet: Identifiable, Hashable, Codable {
    var id: String
    var subjectID: String
    var folderID: String?
    var name: Bilingual
    var summary: Bilingual = ""
    var order: Int = 0
    var freePreviewCount: Int = 5
    /// One-off price (GBP) to unlock just this set.
    var price: Double = 0.99
    var published: Bool = true
    /// The card shown as this set's thumbnail (falls back to the first card).
    var coverCardID: String?
}

/// A named section inside a set.
struct MiniSet: Identifiable, Hashable, Codable {
    var id: String
    var setID: String
    var name: Bilingual
    var summary: Bilingual = ""
    var order: Int = 0
}

/// Where a card face's picture comes from.
enum CardImageSource: Hashable, Codable {
    /// Uploaded PNG stored in CloudKit (Welsh variant optional).
    case cloud(hasWelsh: Bool)
    /// A plain URL (used for bundled/demo content).
    case url(Bilingual)
}

/// One side of a flashcard: an uploaded image, text, or both.
struct CardFace: Hashable, Codable {
    var text: Bilingual?
    var image: CardImageSource?

    static func text(_ en: String, cy: String? = nil) -> CardFace {
        CardFace(text: Bilingual(en, cy: cy), image: nil)
    }

    static func cloudImage(hasWelsh: Bool) -> CardFace {
        CardFace(text: nil, image: .cloud(hasWelsh: hasWelsh))
    }
}

enum CardSide: String, Codable {
    case question = "q"
    case answer = "a"
}

struct Flashcard: Identifiable, Hashable, Codable {
    var id: String
    var setID: String
    var miniSetID: String?
    /// The number from the uploaded file names (q3.png / a3.png → 3).
    var number: Int = 0
    var order: Int = 0
    var question: CardFace
    var answer: CardFace
    var subtopic: Bilingual = ""
    /// Server modification stamp, used to invalidate cached images.
    var version: Int = 0

    func face(_ side: CardSide) -> CardFace { side == .question ? question : answer }
    var isImageCard: Bool { question.image != nil }
}

/// Everything students browse, cached to disk for offline use.
struct Catalogue: Codable, Sendable {
    var subjects: [Subject]
    var folders: [Folder]
    var sets: [FlashcardSet]
    var miniSets: [MiniSet]
    var cards: [Flashcard]

    static let empty = Catalogue(subjects: [], folders: [], sets: [], miniSets: [], cards: [])
}
