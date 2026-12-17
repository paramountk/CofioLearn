import SwiftUI

/// A two-sided flashcard with a 3D flip. Supports text and image faces.
struct FlashcardView: View {
    @Environment(\.contentLanguage) private var language
    var card: Flashcard
    var accent: Color
    var flipped: Bool
    var miniSetLabel: String?

    var body: some View {
        ZStack {
            side(.question)
                .opacity(flipped ? 0 : 1)
            side(.answer)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(flipped ? 1 : 0)
        }
        .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: flipped)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Double tap to flip the card")
    }

    @ViewBuilder
    private func side(_ side: CardSide) -> some View {
        if card.isImageCard {
            imageFace(side)
        } else if side == .question {
            face(card.question, title: "Question", isAnswer: false)
        } else {
            face(card.answer, title: "Answer", isAnswer: true)
        }
    }

    /// Uploaded 1000 × 705 card artwork, shown edge to edge at its own aspect ratio.
    private func imageFace(_ side: CardSide) -> some View {
        CardImageView(card: card, side: side, maxPixel: 2000)
            .clipShape(.rect(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(accent.opacity(side == .answer ? 0.6 : 0.25), lineWidth: 1.5)
            }
            .overlay(alignment: .topLeading) {
                Text(side == .question ? "Q\(card.number)" : "A\(card.number)")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(side == .answer ? Theme.success : accent, in: .capsule)
                    .padding(10)
            }
            .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(side == .question ? Text("Question card \(card.number)") : Text("Answer card \(card.number)"))
    }

    private func face(_ face: CardFace, title: LocalizedStringKey, isAnswer: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.caption.weight(.heavy))
                    .tracking(1.5)
                    .textCase(.uppercase)
                if let miniSetLabel, !miniSetLabel.isEmpty {
                    Chip(text: miniSetLabel, tint: isAnswer ? .white : accent, filled: false)
                }
                if !card.subtopic.isEmpty {
                    Chip(text: card.subtopic(language), tint: isAnswer ? .white : .secondary)
                }
                Spacer()
                Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                    .font(.footnote)
                    .opacity(0.6)
            }
            .foregroundStyle(isAnswer ? .white : accent)
            .padding(.horizontal, 20)
            .padding(.top, 18)

            Spacer(minLength: 12)
            FaceContent(face: face, isAnswer: isAnswer)
                .padding(.horizontal, 24)
            Spacer(minLength: 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 28)
                .fill(isAnswer ? AnyShapeStyle(Theme.gradient(for: accent)) : AnyShapeStyle(.background))
                .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 28)
                .strokeBorder(accent.opacity(isAnswer ? 0 : 0.25), lineWidth: 1.5)
        }
    }
}

/// The body of one card face: text, image, or both.
private struct FaceContent: View {
    @Environment(\.contentLanguage) private var language
    var face: CardFace
    var isAnswer: Bool

    var body: some View {
        VStack(spacing: 16) {
            if case .url(let urls) = face.image, let imageURL = URL(string: urls(language)) {
                AsyncImage(url: imageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                            .clipShape(.rect(cornerRadius: 12))
                    case .failure:
                        Label("Image unavailable", systemImage: "photo.badge.exclamationmark")
                            .foregroundStyle(.secondary)
                    default:
                        ProgressView()
                    }
                }
            }
            if let text = face.text?(language), !text.isEmpty {
                Text(text)
                    .font(.system(isAnswer ? .title3 : .title2, design: .rounded, weight: isAnswer ? .medium : .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(isAnswer ? .white : .primary)
                    .minimumScaleFactor(0.6)
            }
        }
    }
}

#Preview {
    FlashcardView(card: SampleContent.cards[10], accent: Color(hex: "#0EA5E9"), flipped: false, miniSetLabel: nil)
        .frame(height: 460)
        .padding()
}
