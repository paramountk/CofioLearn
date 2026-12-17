import SwiftUI
import StoreKit

/// Unlock options for a set: the set itself, its folder, the whole subject,
/// or All-Access. Native replacement for the Stripe `PurchaseModal`.
struct PaywallView: View {
    @Environment(ContentStore.self) private var content
    @Environment(StoreManager.self) private var store
    @Environment(\.contentLanguage) private var language
    @Environment(\.purchase) private var purchase
    @Environment(\.dismiss) private var dismiss

    var set: FlashcardSet

    @State private var selected: String?
    @State private var isPurchasing = false
    @State private var message: String?

    private struct Option: Identifiable {
        let id: String
        let title: String
        let detail: String
        let icon: String
        let fallbackPrice: Double
        let includesTutor: Bool
        let isSubscription: Bool
    }

    private var options: [Option] {
        let subject = content.subject(set.subjectID)
        var list: [Option] = []
        if !content.isFreeSet(set) {
            list.append(Option(id: ProductID.set(set), title: "This set",
                               detail: "Every card in \(set.name(language)), forever.",
                               icon: "rectangle.stack.fill", fallbackPrice: set.price,
                               includesTutor: true, isSubscription: false))
        }
        if let folder = content.folder(set.folderID) {
            list.append(Option(id: ProductID.folder(folder.id),
                               title: "Whole folder · \(folder.name(language))",
                               detail: "Every set in this folder, forever.",
                               icon: "folder.fill", fallbackPrice: folder.price,
                               includesTutor: false, isSubscription: false))
        }
        list.append(Option(id: ProductID.subject(set.subjectID),
                           title: "All of \(subject?.name(language) ?? "this subject")",
                           detail: "Every set in the subject, forever.",
                           icon: "books.vertical.fill", fallbackPrice: subject?.price ?? 6.99,
                           includesTutor: true, isSubscription: false))
        list.append(Option(id: ProductID.allAccess, title: "All-Access",
                           detail: "Every subject, plus Answer Builder and Mock Exams.",
                           icon: "crown.fill", fallbackPrice: 19.99,
                           includesTutor: true, isSubscription: true))
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    VStack(spacing: 12) {
                        ForEach(options) { option in
                            optionRow(option)
                        }
                    }
                    if let message {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    Button {
                        Task { await buy() }
                    } label: {
                        Group {
                            if isPurchasing { ProgressView() } else { Text("Continue") }
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(selected == nil || isPurchasing)

                    Button("Restore purchases") { Task { await store.restore() } }
                        .font(.footnote)
                }
                .padding()
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Unlock")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .onAppear { selected = selected ?? options.first?.id }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.open.fill")
                .font(.largeTitle)
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(Theme.heroGradient, in: .circle)
            Text("Unlock \(set.name(language))")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("\(content.cardCount(for: set)) cards · pay once, keep forever")
                .foregroundStyle(.secondary)
        }
        .padding(.top)
    }

    private func optionRow(_ option: Option) -> some View {
        let isSelected = selected == option.id
        return Button {
            withAnimation(.snappy) { selected = option.id }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: option.icon)
                    .font(.title3)
                    .foregroundStyle(isSelected ? .white : Theme.brand)
                    .frame(width: 44, height: 44)
                    .background(isSelected ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Theme.brand.opacity(0.12)),
                                in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(option.title).font(.headline)
                    Text(option.detail).font(.caption).foregroundStyle(.secondary)
                    if option.includesTutor {
                        Label("Includes AI tutor", systemImage: "sparkles")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.brand)
                    }
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(store.price(for: option.id, fallback: option.fallbackPrice)).font(.headline)
                    if option.isSubscription { Text("/ month").font(.caption).foregroundStyle(.secondary) }
                }
            }
            .padding(14)
            .background(.background.secondary, in: .rect(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(isSelected ? Theme.brand : .clear, lineWidth: 2)
            }
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    private func buy() async {
        guard let selected else { return }
        guard let product = store.products[selected] else {
            message = "This product isn't available yet. Add it in App Store Connect (or the StoreKit configuration file) to enable purchases."
            return
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            let result = try await purchase(product)
            if await store.handle(result) { dismiss() }
        } catch {
            message = error.localizedDescription
        }
    }
}
