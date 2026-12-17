import SwiftUI
import SwiftData

/// Subject page: its folders (each a purchasable bundle) and any top-level sets.
struct SubjectView: View {
    @Environment(ContentStore.self) private var content
    @Environment(StoreManager.self) private var store
    @Environment(\.contentLanguage) private var language
    @Query private var progress: [SetProgress]
    var subject: Subject

    var body: some View {
        let folders = content.folders(in: subject)
        let loose = content.looseSets(in: subject)

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                hero
                if !folders.isEmpty {
                    SectionHeader(title: "Folders")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                        ForEach(folders) { folder in
                            NavigationLink(value: BrowseRoute.sets(subject: subject, folder: folder)) {
                                folderTile(folder)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !loose.isEmpty {
                    SectionHeader(title: folders.isEmpty ? "Sets" : "More sets")
                    ForEach(loose) { set in
                        NavigationLink(value: BrowseRoute.set(set)) {
                            SetRow(set: set, progress: progress.first { $0.setID == set.id })
                        }
                        .buttonStyle(.plain)
                    }
                }
                if folders.isEmpty && loose.isEmpty {
                    ContentUnavailableView("No sets yet", systemImage: "rectangle.stack",
                                           description: Text("New sets are added regularly — check back soon."))
                }
            }
            .padding()
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(subject.name(language))
        .inlineNavigationTitle()
    }

    private var hero: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: subject.symbol)
                    Text("\(subject.examBoard) · \(subject.level)").font(.subheadline.weight(.semibold))
                }
                .opacity(0.9)
                Text(subject.name(language)).font(.title.bold())
                if !subject.summary.isEmpty {
                    Text(subject.summary(language)).font(.callout).opacity(0.9)
                }
                if store.ownsSubject(subject.id) {
                    Chip(text: "Unlocked", systemImage: "checkmark.seal.fill", tint: .white)
                }
            }
            Spacer(minLength: 0)
            CardThumbnail(card: content.coverCard(for: subject), accent: subject.color)
                .frame(width: 120)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                .rotationEffect(.degrees(4))
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.gradient(for: subject.color), in: .rect(cornerRadius: Theme.cardRadius))
    }

    private func folderTile(_ folder: Folder) -> some View {
        let sets = content.sets(in: subject, folder: folder)
        let owned = store.ownsFolder(folder)
        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                CardThumbnail(card: sets.first.flatMap { content.coverCard(for: $0) }, accent: subject.color)
                Image(systemName: folder.symbol)
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(subject.color, in: .circle)
                    .padding(6)
            }
            Text(folder.name(language)).font(.headline).foregroundStyle(.primary)
            HStack {
                Text("^[\(sets.count) set](inflect: true)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if owned {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.success)
                } else {
                    Text(store.price(for: ProductID.folder(folder.id), fallback: folder.price))
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
    }
}

/// The sets inside a folder (or all of a subject's sets).
struct SetListView: View {
    @Environment(ContentStore.self) private var content
    @Environment(StoreManager.self) private var store
    @Environment(\.contentLanguage) private var language
    @Query private var progress: [SetProgress]
    var subject: Subject
    var folder: Folder?

    @State private var paywallSet: FlashcardSet?

    private var sets: [FlashcardSet] { content.sets(in: subject, folder: folder) }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if let folder, !store.ownsFolder(folder), let first = sets.first {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Get the whole folder").font(.headline)
                            Text("The first set is free. Unlock all \(sets.count) for \(store.price(for: ProductID.folder(folder.id), fallback: folder.price)).")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Unlock") { paywallSet = first }.buttonStyle(.glassProminent)
                    }
                    .surface()
                }
                ForEach(sets) { set in
                    NavigationLink(value: BrowseRoute.set(set)) {
                        SetRow(set: set, progress: progress.first { $0.setID == set.id })
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if sets.isEmpty {
                ContentUnavailableView("No sets yet", systemImage: "rectangle.stack",
                                       description: Text("New sets are added regularly — check back soon."))
            }
        }
        .navigationTitle(folder?.name(language) ?? String(localized: "All sets"))
        .sheet(item: $paywallSet) { PaywallView(set: $0) }
    }
}
