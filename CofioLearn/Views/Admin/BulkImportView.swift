import SwiftUI

/// Bulk upload: pick q1/a1, q2/a2… PNGs (or a folder of them), review the
/// pairing, then upload them all to the set.
struct BulkImportView: View {
    @Environment(ContentStore.self) private var content
    @Environment(AdminService.self) private var admin
    @Environment(\.dismiss) private var dismiss
    var set: FlashcardSet

    @State private var picking = false
    @State private var scan: CardImportScan?
    @State private var replaceExisting = true
    @State private var uploading = false
    @State private var uploaded = 0
    @State private var finishedCount: Int?
    @State private var error: String?

    private var existingNumbers: Set<Int> { Set(content.cards(in: set).map(\.number)) }

    /// Pairs that will actually be uploaded.
    private var toUpload: [CardImportPair] {
        (scan?.complete ?? []).filter { replaceExisting || !existingNumbers.contains($0.number) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let finishedCount {
                    Section {
                        Label("Uploaded \(finishedCount) cards to \(set.name.en).", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Theme.success)
                    }
                }
                instructions
                if let scan { review(scan) }
            }
            .navigationTitle("Upload cards")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(finishedCount == nil ? "Cancel" : "Done") { dismiss() }.disabled(uploading)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if uploading {
                        ProgressView()
                    } else if scan != nil {
                        Button("Upload \(toUpload.count)") { Task { await upload() } }
                            .disabled(toUpload.isEmpty)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if uploading {
                    VStack(spacing: 6) {
                        ProgressView(value: Double(uploaded), total: Double(max(toUpload.count, 1)))
                        Text("Uploading \(uploaded) of \(toUpload.count) cards… keep the app open.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding()
                    .glassEffect(in: .rect(cornerRadius: 18))
                    .padding()
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: CardImporter.allowedTypes,
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    do {
                        finishedCount = nil
                        scan = try CardImporter.scan(urls)
                    } catch {
                        self.error = "Couldn't read those files. \(error.localizedDescription)"
                    }
                case .failure(let failure):
                    error = failure.localizedDescription
                }
            }
            .errorAlert($error)
        }
        .interactiveDismissDisabled(uploading)
    }

    private var instructions: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("Name each file by card number", systemImage: "textformat.123").font(.headline)
                Text("**q1.png** + **a1.png** → card 1 (question + answer)\n**q2.png** + **a2.png** → card 2, and so on.")
                Text("Optional Welsh versions: **q1_cy.png**, **a1_cy.png**.")
                    .foregroundStyle(.secondary)
                Text("Images should be \(CardMetrics.pixelWidth) × \(CardMetrics.pixelHeight) px PNGs.")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            .padding(.vertical, 4)
            Button(scan == nil ? "Choose files or a folder…" : "Choose different files…", systemImage: "folder") {
                picking = true
            }
            .disabled(uploading)
        }
    }

    @ViewBuilder
    private func review(_ scan: CardImportScan) -> some View {
        let conflicts = scan.complete.filter { existingNumbers.contains($0.number) }

        Section("Summary") {
            LabeledContent("Complete cards", value: "\(scan.complete.count)")
            if !scan.incomplete.isEmpty {
                LabeledContent("Missing a partner") {
                    Text(scan.incomplete.map { "\($0.question == nil ? "q" : "a")\($0.number)" }.joined(separator: ", "))
                        .foregroundStyle(Theme.danger)
                }
            }
            if scan.sizeWarnings > 0 {
                Label("\(scan.sizeWarnings) images aren't \(CardMetrics.pixelWidth)×\(CardMetrics.pixelHeight). They'll still upload but may look letterboxed.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.streak)
                    .font(.callout)
            }
            if !scan.unrecognised.isEmpty {
                LabeledContent("Ignored (name not recognised)") {
                    Text(scan.unrecognised.prefix(8).joined(separator: ", ") + (scan.unrecognised.count > 8 ? "…" : ""))
                        .foregroundStyle(.secondary)
                }
            }
            if !scan.duplicates.isEmpty {
                LabeledContent("Duplicates (last one used)", value: scan.duplicates.joined(separator: ", "))
            }
            if !conflicts.isEmpty {
                Toggle("Replace \(conflicts.count) existing cards with the same number", isOn: $replaceExisting)
            }
        }

        Section("Cards") {
            ForEach(scan.pairs) { pair in
                ImportPairRow(pair: pair, exists: existingNumbers.contains(pair.number),
                              skipped: existingNumbers.contains(pair.number) && !replaceExisting)
            }
        }
    }

    private func upload() async {
        let pairs = toUpload
        uploading = true
        uploaded = 0
        defer { uploading = false }
        do {
            try await admin.upload(pairs, to: set, in: content) { done in uploaded = done }
            finishedCount = pairs.count
            scan = nil
        } catch {
            self.error = "Upload stopped after \(uploaded) cards. \(error.localizedDescription) You can upload again — finished cards will simply be replaced."
        }
    }
}

private struct ImportPairRow: View {
    var pair: CardImportPair
    var exists: Bool
    var skipped: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text("\(pair.number)")
                .font(.headline.monospacedDigit())
                .frame(width: 34)
            LocalThumbnail(url: pair.question, label: "q\(pair.number)")
            LocalThumbnail(url: pair.answer, label: "a\(pair.number)")
            VStack(alignment: .leading, spacing: 4) {
                if !pair.isComplete {
                    Chip(text: pair.question == nil ? "No question" : "No answer", systemImage: "xmark", tint: Theme.danger)
                } else if skipped {
                    Chip(text: "Skipped", tint: .secondary)
                } else if exists {
                    Chip(text: "Replaces", systemImage: "arrow.triangle.2.circlepath", tint: Theme.streak)
                } else {
                    Chip(text: "New", systemImage: "plus", tint: Theme.success)
                }
                if pair.hasWelsh { Chip(text: "Welsh", tint: Theme.brand) }
                if !pair.wrongSize.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.streak)
                        .help(pair.wrongSize.joined(separator: "\n"))
                        .accessibilityLabel("Unexpected size: \(pair.wrongSize.joined(separator: ", "))")
                }
            }
            Spacer(minLength: 0)
        }
        .opacity(skipped ? 0.5 : 1)
    }
}

/// Thumbnail of a not-yet-uploaded local image file.
private struct LocalThumbnail: View {
    var url: URL?
    var label: String
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.background.secondary)
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else if url == nil {
                Text(label).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .aspectRatio(CardMetrics.aspectRatio, contentMode: .fit)
        .frame(width: 84)
        .clipShape(.rect(cornerRadius: 6))
        .task(id: url) {
            guard let url else { return }
            image = CardImageStore.decode(url, maxPixel: 240)
        }
    }
}
