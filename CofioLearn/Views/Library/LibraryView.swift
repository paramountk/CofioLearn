import SwiftUI
import SwiftData

/// Sets the student can fully study, grouped by subject (replaces MyLibrary.jsx).
struct LibraryView: View {
    @Environment(ContentStore.self) private var content
    @Environment(StoreManager.self) private var store
    @Environment(\.contentLanguage) private var language
    @Query private var progress: [SetProgress]

    private var ownedBySubject: [(Subject, [FlashcardSet])] {
        content.subjects.compactMap { subject in
            let sets = content.sets(in: subject).filter { store.hasSetAccess($0, content: content) }
            return sets.isEmpty ? nil : (subject, sets)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if ownedBySubject.isEmpty {
                        ContentUnavailableView("Your library is empty", systemImage: "books.vertical",
                                               description: Text("Unlock a set or start a free one from Discover."))
                    }
                    ForEach(ownedBySubject, id: \.0.id) { subject, sets in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: subject.symbol).foregroundStyle(subject.color)
                                Text(subject.name(language)).font(.title3.bold())
                            }
                            ForEach(sets) { set in
                                NavigationLink(value: BrowseRoute.set(set)) {
                                    SetRow(set: set, progress: progress.first { $0.setID == set.id })
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding()
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("My Library")
            .navigationDestination(for: BrowseRoute.self) { route in
                switch route {
                case .subject(let subject): SubjectView(subject: subject)
                case .sets(let subject, let folder): SetListView(subject: subject, folder: folder)
                case .set(let set): SetDetailView(set: set)
                }
            }
        }
    }
}
