import SwiftUI

/// Manage one set: details, its cards (bulk import / bulk delete), and covers.
struct AdminSetView: View {
    @Environment(ContentStore.self) private var content
    @Environment(AdminService.self) private var admin
    var setID: String

    @State private var editing: FlashcardSet?
    @State private var importing = false
    @State private var selecting = false
    @State private var selection: Set<String> = []
    @State private var confirmDelete = false
    @State private var confirmDeleteAll = false
    @State private var previewCard: Flashcard?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        if let set = content.set(setID) {
            page(set)
        } else {
            ContentUnavailableView("Set deleted", systemImage: "trash")
        }
    }

    private func page(_ set: FlashcardSet) -> some View {
        let cards = content.cards(in: set)
        let subject = content.subject(set.subjectID)
        let accent = subject?.color ?? Theme.brand

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(set, subject: subject, cardCount: cards.count, accent: accent)

                if cards.isEmpty {
                    ContentUnavailableView {
                        Label("No cards yet", systemImage: "photo.stack")
                    } description: {
                        Text("Upload PNGs named q1.png and a1.png, q2.png and a2.png… Each q/a pair becomes one flashcard.")
                    } actions: {
                        Button("Upload cards", systemImage: "square.and.arrow.up") { importing = true }
                            .buttonStyle(.glassProminent)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 14) {
                        ForEach(cards) { card in
                            cardCell(card, set: set, subject: subject, accent: accent)
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(set.name.en)
        .inlineNavigationTitle()
        .toolbar { toolbar(set, cards: cards) }
        .disabled(working)
        .overlay { if working { ProgressView().controlSize(.large) } }
        .sheet(item: $editing) { SetEditor(set: $0, isNew: false) }
        .sheet(isPresented: $importing) { BulkImportView(set: set) }
        .sheet(item: $previewCard) { card in
            AdminCardPreview(card: card, set: set, subject: subject)
        }
        .confirmationDialog("Delete \(selection.count) cards?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete \(selection.count) cards", role: .destructive) { deleteCards(selection) }
        } message: {
            Text("They'll be removed for every student. This can't be undone.")
        }
        .confirmationDialog("Delete all \(cards.count) cards?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("Delete all cards", role: .destructive) { deleteCards(Set(cards.map(\.id))) }
        }
        .errorAlert($error)
    }

    private func header(_ set: FlashcardSet, subject: Subject?, cardCount: Int, accent: Color) -> some View {
        HStack(alignment: .top, spacing: 16) {
            CardThumbnail(card: content.coverCard(for: set), accent: accent).frame(width: 150)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(set.name.en).font(.title2.bold())
                    if !set.published { Chip(text: "Hidden", tint: .orange) }
                    if content.isFreeSet(set) { Chip(text: "Free set", tint: Theme.success) }
                }
                Text([subject?.name.en, content.folder(set.folderID)?.name.en].compactMap { $0 }.joined(separator: " › "))
                    .foregroundStyle(.secondary)
                Text("\(cardCount) cards · \(formatGBP(set.price)) · \(set.freePreviewCount) free preview")
                    .font(.subheadline)
                HStack {
                    Button("Edit set", systemImage: "pencil") { editing = set }
                        .buttonStyle(.glass)
                    Button("Upload cards", systemImage: "square.and.arrow.up") { importing = true }
                        .buttonStyle(.glassProminent)
                }
                .padding(.top, 4)
            }
        }
    }

    private func cardCell(_ card: Flashcard, set: FlashcardSet, subject: Subject?, accent: Color) -> some View {
        let selected = selection.contains(card.id)
        let isSetCover = content.coverCard(for: set)?.id == card.id
        return Button {
            if selecting {
                if selected { selection.remove(card.id) } else { selection.insert(card.id) }
            } else {
                previewCard = card
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                CardThumbnail(card: card, accent: accent)
                    .overlay {
                        if selecting {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(selected ? accent.opacity(0.25) : .clear)
                                .strokeBorder(selected ? accent : .clear, lineWidth: 3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if selecting {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(selected ? accent : .white)
                                .shadow(radius: 2)
                                .padding(6)
                        }
                    }
                HStack(spacing: 6) {
                    Text("q\(card.number) / a\(card.number)").font(.caption.monospaced().weight(.semibold))
                    if case .cloud(true) = card.question.image { Chip(text: "CY", tint: Theme.brand) }
                    Spacer()
                    if isSetCover {
                        Image(systemName: "photo.fill").font(.caption).foregroundStyle(accent)
                            .accessibilityLabel("Set thumbnail")
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Use as set thumbnail", systemImage: "photo") { setCover(card, of: set) }
            if let subject {
                Button("Use as subject thumbnail", systemImage: "photo.on.rectangle") { setCover(card, of: subject) }
            }
            Button("Delete card", systemImage: "trash", role: .destructive) { deleteCards([card.id]) }
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ set: FlashcardSet, cards: [Flashcard]) -> some ToolbarContent {
        if !cards.isEmpty {
            ToolbarItemGroup(placement: .primaryAction) {
                if selecting {
                    Button(selection.count == cards.count ? "Deselect all" : "Select all") {
                        selection = selection.count == cards.count ? [] : Set(cards.map(\.id))
                    }
                    Button("Delete (\(selection.count))", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        .disabled(selection.isEmpty)
                    Button("Done") {
                        selecting = false
                        selection = []
                    }
                } else {
                    Button("Select") { selecting = true }
                    Menu("More", systemImage: "ellipsis.circle") {
                        Button("Delete all cards", systemImage: "trash", role: .destructive) { confirmDeleteAll = true }
                    }
                }
            }
        }
    }

    // MARK: Actions

    private func deleteCards(_ ids: Set<String>) {
        run {
            try await admin.deleteCards(ids, in: content)
            selection.subtract(ids)
            if selection.isEmpty { selecting = false }
        }
    }

    private func setCover(_ card: Flashcard, of set: FlashcardSet) {
        var updated = set
        updated.coverCardID = card.id
        run { try await admin.save(updated, in: content) }
    }

    private func setCover(_ card: Flashcard, of subject: Subject) {
        var updated = subject
        updated.coverCardID = card.id
        run { try await admin.save(updated, in: content) }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task {
            working = true
            defer { working = false }
            do { try await work() } catch { self.error = error.localizedDescription }
        }
    }
}

/// Large view of both sides of a card, with cover/delete actions.
struct AdminCardPreview: View {
    @Environment(ContentStore.self) private var content
    @Environment(AdminService.self) private var admin
    @Environment(\.dismiss) private var dismiss
    var card: Flashcard
    var set: FlashcardSet
    var subject: Subject?

    @State private var language: AppLanguage = .english
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if case .cloud(true) = card.question.image {
                        Picker("Language", selection: $language) {
                            ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    side("Question · q\(card.number)", .question)
                    side("Answer · a\(card.number)", .answer)
                }
                .padding()
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .environment(\.contentLanguage, language)
            .navigationTitle("Card \(card.number)")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu("Actions", systemImage: "ellipsis.circle") {
                        Button("Use as set thumbnail", systemImage: "photo") {
                            var s = set
                            s.coverCardID = card.id
                            act { try await admin.save(s, in: content) }
                        }
                        if var subject {
                            Button("Use as subject thumbnail", systemImage: "photo.on.rectangle") {
                                subject.coverCardID = card.id
                                act { try await admin.save(subject, in: content) }
                            }
                        }
                        Button("Delete card", systemImage: "trash", role: .destructive) {
                            act { try await admin.deleteCards([card.id], in: content) }
                        }
                    }
                }
            }
            .errorAlert($error)
        }
    }

    private func side(_ title: String, _ side: CardSide) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            CardImageView(card: card, side: side)
                .clipShape(.rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.black.opacity(0.08)) }
        }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
