import Foundation
import Observation

/// Where course content comes from.
protocol ContentSource: Sendable {
    func loadCatalogue() async throws -> Catalogue
}

/// Production content: the CloudKit public database.
struct CloudKitContentSource: ContentSource {
    func loadCatalogue() async throws -> Catalogue {
        try await CloudKitService.shared.fetchCatalogue()
    }
}

/// Bundled demo content (previews and the debug "demo content" switch).
struct SampleContentSource: ContentSource {
    func loadCatalogue() async throws -> Catalogue {
        SampleContent.catalogue
    }
}

extension SampleContent {
    static var catalogue: Catalogue {
        Catalogue(subjects: subjects, folders: folders, sets: sets, miniSets: miniSets, cards: cards)
    }
}

/// In-memory catalogue plus lookup/grouping helpers. Loads the last cached
/// copy instantly, then refreshes from CloudKit.
@Observable
final class ContentStore {
    private(set) var subjects: [Subject] = []
    private(set) var folders: [Folder] = []
    /// All sets, including unpublished ones (admins see those).
    private(set) var allSets: [FlashcardSet] = []
    private(set) var miniSets: [MiniSet] = []
    private(set) var cards: [Flashcard] = []
    private(set) var isLoading = false
    private(set) var loadError: String?
    private(set) var lastUpdated: Date?

    /// Published sets — what students browse.
    var sets: [FlashcardSet] { allSets.filter(\.published) }

    private let source: any ContentSource
    private let cacheURL: URL?

    init(source: any ContentSource = ContentStore.defaultSource, cacheName: String? = "catalogue.json") {
        self.source = source
        self.cacheURL = cacheName.map {
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent($0)
        }
        if let cacheURL, let data = try? Data(contentsOf: cacheURL),
           let cached = try? JSONDecoder().decode(Catalogue.self, from: data) {
            apply(cached)
        }
    }

    static var defaultSource: any ContentSource {
        // Unsigned builds have no iCloud entitlement — show the demo catalogue.
        guard CloudKitService.isEnabled else { return SampleContentSource() }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "useDemoContent") { return SampleContentSource() }
        #endif
        return CloudKitContentSource()
    }

    static var preview: ContentStore {
        let store = ContentStore(source: SampleContentSource(), cacheName: nil)
        store.apply(SampleContent.catalogue)
        return store
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let catalogue = try await source.loadCatalogue()
            apply(catalogue)
            persist()
            loadError = nil
            lastUpdated = .now
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func apply(_ catalogue: Catalogue) {
        subjects = catalogue.subjects
        folders = catalogue.folders
        allSets = catalogue.sets
        miniSets = catalogue.miniSets
        cards = catalogue.cards
    }

    private func persist() {
        guard let cacheURL else { return }
        let catalogue = Catalogue(subjects: subjects, folders: folders, sets: allSets, miniSets: miniSets, cards: cards)
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(catalogue) { try? data.write(to: cacheURL, options: .atomic) }
    }

    // MARK: Lookups

    func subject(_ id: String) -> Subject? { subjects.first { $0.id == id } }
    func folder(_ id: String?) -> Folder? { id.flatMap { id in folders.first { $0.id == id } } }
    func set(_ id: String) -> FlashcardSet? { allSets.first { $0.id == id } }
    func card(_ id: String?) -> Flashcard? { id.flatMap { id in cards.first { $0.id == id } } }

    var sortedSubjects: [Subject] { subjects.sorted { ($0.order, $0.name.en) < ($1.order, $1.name.en) } }

    func folders(in subject: Subject) -> [Folder] {
        folders.filter { $0.subjectID == subject.id }.sorted { ($0.order, $0.name.en) < ($1.order, $1.name.en) }
    }

    /// Published sets in a subject, optionally limited to one folder.
    func sets(in subject: Subject, folder: Folder? = nil, includeUnpublished: Bool = false) -> [FlashcardSet] {
        (includeUnpublished ? allSets : sets)
            .filter { $0.subjectID == subject.id && (folder == nil || $0.folderID == folder?.id) }
            .sorted { ($0.order, $0.name.en) < ($1.order, $1.name.en) }
    }

    /// Sets in a subject that aren't in any folder.
    func looseSets(in subject: Subject, includeUnpublished: Bool = false) -> [FlashcardSet] {
        sets(in: subject, includeUnpublished: includeUnpublished).filter { folder($0.folderID) == nil }
    }

    func miniSets(in set: FlashcardSet) -> [MiniSet] {
        miniSets.filter { $0.setID == set.id }.sorted { $0.order < $1.order }
    }

    /// Cards in study order: ungrouped first, then by mini-set order, then number.
    func cards(in set: FlashcardSet) -> [Flashcard] {
        let msOrder = Dictionary(uniqueKeysWithValues: miniSets(in: set).enumerated().map { ($1.id, $0) })
        return cards.filter { $0.setID == set.id }.sorted { a, b in
            let ai = a.miniSetID.map { msOrder[$0] ?? 99 } ?? -1
            let bi = b.miniSetID.map { msOrder[$0] ?? 99 } ?? -1
            return ai != bi ? ai < bi : (a.order, a.number) < (b.order, b.number)
        }
    }

    func cardCount(for set: FlashcardSet) -> Int {
        cards.reduce(0) { $0 + ($1.setID == set.id ? 1 : 0) }
    }

    func setCount(for subject: Subject) -> Int {
        sets.reduce(0) { $0 + ($1.subjectID == subject.id ? 1 : 0) }
    }

    var examBoards: [String] { Array(Set(subjects.map(\.examBoard))).filter { !$0.isEmpty }.sorted() }

    // MARK: Thumbnails

    /// The set's chosen cover card, or its first card.
    func coverCard(for set: FlashcardSet) -> Flashcard? {
        card(set.coverCardID).flatMap { $0.setID == set.id ? $0 : nil } ?? cards(in: set).first
    }

    /// The subject's chosen cover card, or the cover of its first set.
    func coverCard(for subject: Subject) -> Flashcard? {
        if let chosen = card(subject.coverCardID) { return chosen }
        return sets(in: subject, includeUnpublished: true).lazy.compactMap { self.coverCard(for: $0) }.first
    }

    /// Every card in a subject (for the subject cover picker).
    func cards(in subject: Subject) -> [Flashcard] {
        sets(in: subject, includeUnpublished: true).flatMap { cards(in: $0) }
    }

    // MARK: Free set rule

    /// The first published set in each folder (or among a subject's loose
    /// sets) is free to study — the native version of the web app's
    /// "first set in each unit is free" rule.
    func isFreeSet(_ set: FlashcardSet) -> Bool {
        guard let subject = subject(set.subjectID) else { return false }
        let siblings: [FlashcardSet]
        if let folder = folder(set.folderID) {
            siblings = sets(in: subject, folder: folder)
        } else {
            siblings = looseSets(in: subject)
        }
        return siblings.first?.id == set.id
    }

    // MARK: Local mutations (called after a successful CloudKit write)

    func upsert(_ subject: Subject) { replace(&subjects, subject); persist() }
    func upsert(_ folder: Folder) { replace(&folders, folder); persist() }
    func upsert(_ set: FlashcardSet) { replace(&allSets, set); persist() }

    func upsert(cards newCards: [Flashcard]) {
        for card in newCards { replace(&cards, card) }
        persist()
    }

    func removeSubject(_ id: String) {
        let setIDs = Set(allSets.filter { $0.subjectID == id }.map(\.id))
        subjects.removeAll { $0.id == id }
        folders.removeAll { $0.subjectID == id }
        allSets.removeAll { $0.subjectID == id }
        cards.removeAll { setIDs.contains($0.setID) }
        persist()
    }

    func removeFolder(_ id: String) {
        folders.removeAll { $0.id == id }
        for i in allSets.indices where allSets[i].folderID == id { allSets[i].folderID = nil }
        persist()
    }

    func removeSet(_ id: String) {
        allSets.removeAll { $0.id == id }
        cards.removeAll { $0.setID == id }
        persist()
    }

    func removeCards(_ ids: Set<String>) {
        cards.removeAll { ids.contains($0.id) }
        persist()
    }

    private func replace<T: Identifiable>(_ array: inout [T], _ item: T) where T.ID == String {
        if let i = array.firstIndex(where: { $0.id == item.id }) { array[i] = item } else { array.append(item) }
    }
}
