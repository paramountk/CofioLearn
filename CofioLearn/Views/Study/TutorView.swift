import SwiftUI

/// Streaming chat with the on-device tutor about one flashcard.
struct TutorView: View {
    @Environment(\.contentLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    var card: Flashcard
    var setName: String

    @State private var chat = TutorChat()
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            cardSummary
                            ForEach(chat.messages) { message in
                                bubble(message).id(message.id)
                            }
                            if let error = chat.error {
                                Label(error, systemImage: "exclamationmark.triangle.fill")
                                    .font(.callout)
                                    .foregroundStyle(Theme.danger)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: chat.messages.last?.text) {
                        if let id = chat.messages.last?.id {
                            withAnimation { proxy.scrollTo(id, anchor: .bottom) }
                        }
                    }
                }
                composer
            }
            .navigationTitle("Cofio Tutor")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await chat.start(card: card, setName: setName, language: language) }
        .presentationDetents([.medium, .large])
    }

    private var cardSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("This card", systemImage: "rectangle.on.rectangle.angled")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            if card.isImageCard {
                HStack(spacing: 8) {
                    CardImageView(card: card, side: .question, maxPixel: 600)
                        .clipShape(.rect(cornerRadius: 8))
                    CardImageView(card: card, side: .answer, maxPixel: 600)
                        .clipShape(.rect(cornerRadius: 8))
                }
            }
            if let q = card.question.text?(language) {
                Text(q).font(.subheadline.weight(.semibold))
            }
            if let a = card.answer.text?(language) {
                Text(a).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 14)
    }

    @ViewBuilder
    private func bubble(_ message: ChatMessage) -> some View {
        let isTutor = message.role == .tutor
        HStack(alignment: .top) {
            if !isTutor { Spacer(minLength: 40) }
            if isTutor {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.brand)
                    .padding(.top, 10)
            }
            Group {
                if message.text.isEmpty {
                    ProgressView().padding(4)
                } else {
                    Text(LocalizedStringKey(message.text))
                        .textSelection(.enabled)
                }
            }
            .padding(12)
            .foregroundStyle(isTutor ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .background(isTutor ? AnyShapeStyle(.background.secondary) : AnyShapeStyle(Theme.brand),
                        in: .rect(cornerRadius: 18))
            if isTutor { Spacer(minLength: 24) }
        }
    }

    private var composer: some View {
        VStack(spacing: 10) {
            if chat.messages.count <= 1 && chat.error == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(chat.suggestions, id: \.self) { suggestion in
                            Button(suggestion) { Task { await chat.send(suggestion) } }
                                .buttonStyle(.glass)
                                .font(.footnote)
                                .disabled(chat.isResponding)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            HStack(spacing: 10) {
                TextField("Ask about this card…", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .glassEffect(in: .rect(cornerRadius: 20))
                    .onSubmit(send)
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.headline).frame(width: 36, height: 36)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || chat.isResponding)
                .accessibilityLabel("Send")
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 10)
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        Task { await chat.send(text) }
    }
}
