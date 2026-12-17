import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Shared helpers

enum Clipboard {
    static func copy(_ string: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = string
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #endif
    }
}

extension View {
    /// Shows `message` in an alert whenever it's non-nil.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Something went wrong", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }

    @ViewBuilder
    func decimalKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }
}

/// GBP price entry plus the App Store product it must match.
struct PriceSection: View {
    @Binding var price: Double
    var productID: String
    var title: LocalizedStringKey

    var body: some View {
        Section {
            LabeledContent(title) {
                TextField("Price", value: $price, format: .currency(code: "GBP"))
                    .multilineTextAlignment(.trailing)
                    .decimalKeyboard()
            }
            LabeledContent("App Store product ID") {
                HStack {
                    Text(productID)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Copy", systemImage: "doc.on.doc") { Clipboard.copy(productID) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
        } header: {
            Text("Pricing")
        } footer: {
            Text("Students are charged the App Store price. Create a non-consumable in App Store Connect with this product ID at the matching price tier.")
        }
    }
}

/// English + optional Welsh text fields.
struct BilingualFields: View {
    var label: String
    @Binding var value: Bilingual
    var axis: Axis = .horizontal

    var body: some View {
        TextField(label, text: $value.en, axis: axis)
        TextField("\(label) (Cymraeg, optional)", text: Binding(
            get: { value.cy ?? "" },
            set: { value.cy = $0.isEmpty ? nil : $0 }
        ), axis: axis)
    }
}

/// Grid of cards to choose a thumbnail from.
struct CoverPicker: View {
    @Environment(\.dismiss) private var dismiss
    var cards: [Flashcard]
    @Binding var selection: String?
    var accent: Color

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Button {
                        selection = nil
                        dismiss()
                    } label: {
                        Label("Automatic (first card)", systemImage: selection == nil ? "checkmark.circle.fill" : "circle")
                    }
                    if cards.isEmpty {
                        ContentUnavailableView("No cards yet", systemImage: "photo.on.rectangle",
                                               description: Text("Upload cards to a set first."))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(cards) { card in
                            Button {
                                selection = card.id
                                dismiss()
                            } label: {
                                VStack(spacing: 6) {
                                    CardThumbnail(card: card, accent: accent)
                                        .overlay {
                                            if selection == card.id {
                                                RoundedRectangle(cornerRadius: 8).strokeBorder(accent, lineWidth: 3)
                                            }
                                        }
                                    Text("Card \(card.number)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Choose thumbnail")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// Row in an editor that opens the cover picker.
struct CoverRow: View {
    @Environment(ContentStore.self) private var content
    var cards: [Flashcard]
    @Binding var coverCardID: String?
    var accent: Color
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            HStack(spacing: 12) {
                CardThumbnail(card: content.card(coverCardID) ?? cards.first, accent: accent)
                    .frame(width: 96)
                VStack(alignment: .leading) {
                    Text("Thumbnail card").foregroundStyle(.primary)
                    Text(coverCardID == nil ? "Automatic (first card)" : "Chosen card")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $picking) { CoverPicker(cards: cards, selection: $coverCardID, accent: accent) }
    }
}

/// Generic save/cancel wrapper for editor forms.
struct EditorSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var canSave: Bool
    var save: () async throws -> Void
    @ViewBuilder var content: Content

    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form { content }
                .formStyle(.grouped)
                .navigationTitle(title)
                .inlineNavigationTitle()
                .disabled(saving)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        if saving {
                            ProgressView()
                        } else {
                            Button("Save") {
                                Task {
                                    saving = true
                                    defer { saving = false }
                                    do {
                                        try await save()
                                        dismiss()
                                    } catch {
                                        self.error = error.localizedDescription
                                    }
                                }
                            }
                            .disabled(!canSave)
                        }
                    }
                }
                .errorAlert($error)
        }
        .interactiveDismissDisabled(saving)
    }
}

// MARK: - Presets

enum EditorPresets {
    static let colors = ["#0EA5E9", "#3B3BD6", "#7C3AED", "#DB2777", "#DC2626", "#EA580C",
                         "#B45309", "#16A34A", "#0D9488", "#475569"]
    static let subjectSymbols = ["book.closed.fill", "atom", "leaf.fill", "flask.fill", "bolt.fill", "function",
                                 "building.columns.fill", "globe.europe.africa.fill", "character.book.closed.fill",
                                 "music.note", "paintpalette.fill", "desktopcomputer", "figure.run", "cross.case.fill"]
    static let folderSymbols = ["folder.fill", "leaf.fill", "flask.fill", "bolt.fill", "function", "book.fill",
                                "globe.europe.africa.fill", "clock.fill", "star.fill"]
    static let boards = ["WJEC", "AQA", "Edexcel", "OCR", "Eduqas", "CCEA"]
}

struct SymbolPicker: View {
    var symbols: [String]
    @Binding var selection: String
    var tint: Color

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 8)], spacing: 8) {
            ForEach(symbols, id: \.self) { symbol in
                Image(systemName: symbol)
                    .frame(width: 40, height: 40)
                    .foregroundStyle(selection == symbol ? .white : tint)
                    .background(selection == symbol ? tint : tint.opacity(0.12), in: .rect(cornerRadius: 10))
                    .onTapGesture { selection = symbol }
                    .accessibilityAddTraits(selection == symbol ? [.isButton, .isSelected] : .isButton)
                    .accessibilityLabel(symbol)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Subject editor

struct SubjectEditor: View {
    @Environment(ContentStore.self) private var content
    @Environment(AdminService.self) private var admin
    @State var subject: Subject
    var isNew: Bool

    var body: some View {
        EditorSheet(title: isNew ? "New subject" : "Edit subject", canSave: !subject.name.en.isEmpty && !subject.examBoard.isEmpty) {
            try await admin.save(subject, in: content)
        } content: {
            Section("Details") {
                BilingualFields(label: "Name", value: $subject.name)
                Picker("Exam board", selection: $subject.examBoard) {
                    ForEach(Array(Set(EditorPresets.boards + [subject.examBoard])).filter { !$0.isEmpty }.sorted(), id: \.self) {
                        Text($0).tag($0)
                    }
                }
                TextField("Level", text: $subject.level)
                BilingualFields(label: "Description", value: $subject.summary, axis: .vertical)
                Stepper("Display order: \(subject.order)", value: $subject.order, in: 0...999)
            }
            Section("Appearance") {
                HStack {
                    ForEach(EditorPresets.colors, id: \.self) { hex in
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 26, height: 26)
                            .overlay { if subject.colorHex == hex { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                            .onTapGesture { subject.colorHex = hex }
                            .accessibilityLabel("Colour \(hex)")
                    }
                }
                SymbolPicker(symbols: EditorPresets.subjectSymbols, selection: $subject.symbol, tint: subject.color)
                if !isNew {
                    CoverRow(cards: content.cards(in: subject), coverCardID: $subject.coverCardID, accent: subject.color)
                }
            }
            PriceSection(price: $subject.price, productID: ProductID.subject(subject.id), title: "Whole subject")
        }
    }
}

// MARK: - Folder editor

struct FolderEditor: View {
    @Environment(ContentStore.self) private var content
    @Environment(AdminService.self) private var admin
    @State var folder: Folder
    var isNew: Bool

    var body: some View {
        let tint = content.subject(folder.subjectID)?.color ?? Theme.brand
        EditorSheet(title: isNew ? "New folder" : "Edit folder", canSave: !folder.name.en.isEmpty) {
            try await admin.save(folder, in: content)
        } content: {
            Section("Details") {
                BilingualFields(label: "Name", value: $folder.name)
                Stepper("Display order: \(folder.order)", value: $folder.order, in: 0...999)
                SymbolPicker(symbols: EditorPresets.folderSymbols, selection: $folder.symbol, tint: tint)
            }
            PriceSection(price: $folder.price, productID: ProductID.folder(folder.id), title: "Whole folder")
        }
    }
}

// MARK: - Set editor

struct SetEditor: View {
    @Environment(ContentStore.self) private var content
    @Environment(AdminService.self) private var admin
    @State var set: FlashcardSet
    var isNew: Bool

    var body: some View {
        let subject = content.subject(set.subjectID)
        let tint = subject?.color ?? Theme.brand
        EditorSheet(title: isNew ? "New set" : "Edit set", canSave: !set.name.en.isEmpty) {
            try await admin.save(set, in: content)
        } content: {
            Section("Details") {
                BilingualFields(label: "Name", value: $set.name)
                BilingualFields(label: "Description", value: $set.summary, axis: .vertical)
                if let subject {
                    Picker("Folder", selection: $set.folderID) {
                        Text("None (top level)").tag(String?.none)
                        ForEach(content.folders(in: subject)) { Text($0.name.en).tag(Optional($0.id)) }
                    }
                }
                Stepper("Display order: \(set.order)", value: $set.order, in: 0...999)
                Toggle("Published (visible to students)", isOn: $set.published)
            }
            Section {
                Stepper("Free preview cards: \(set.freePreviewCount)", value: $set.freePreviewCount, in: 0...50)
                if !isNew {
                    CoverRow(cards: content.cards(in: set), coverCardID: $set.coverCardID, accent: tint)
                }
            } header: {
                Text("Preview")
            } footer: {
                Text("The first set in each folder is always free. Other sets show this many free cards before asking to unlock.")
            }
            PriceSection(price: $set.price, productID: ProductID.set(set), title: "This set")
        }
    }
}
