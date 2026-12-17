import Foundation
import Observation
import CloudKit

/// Tracks the signed-in iCloud account, whether it is an approved admin, and
/// performs all content edits.
///
/// Security model: the Admin tab is only shown when an `Admin` record exists
/// for this account, but the real protection is server-side — in the CloudKit
/// Console the public database's record types grant create/write only to the
/// "Admin" security role, so unapproved accounts can't change content even
/// with a modified app.
@Observable
final class AdminService {
    enum Status: Equatable {
        case checking
        case noICloudAccount
        case notApproved
        case approved
        case error(String)
    }

    private(set) var status: Status = .checking
    private(set) var userRecordName: String?
    private(set) var admins: [AdminAccount] = []

    var isApproved: Bool { status == .approved }

    private let cloud: CloudKitService

    init(cloud: CloudKitService = .shared) {
        self.cloud = cloud
    }

    func refresh() async {
        status = .checking
        guard CloudKitService.isEnabled else {
            status = .error(CloudKitService.NotConfigured().localizedDescription)
            return
        }
        guard await cloud.accountStatus() == .available else {
            status = .noICloudAccount
            return
        }
        do {
            let name = try await cloud.currentUserRecordName()
            userRecordName = name
            status = try await cloud.isApprovedAdmin(name) ? .approved : .notApproved
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    // MARK: Admin management

    func loadAdmins() async throws {
        admins = try await cloud.fetchAdmins().sorted { ($0.approvedAt ?? .distantPast) < ($1.approvedAt ?? .distantPast) }
    }

    func approve(userRecordName: String, displayName: String) async throws {
        try await cloud.approveAdmin(userRecordName: userRecordName.trimmingCharacters(in: .whitespacesAndNewlines),
                                     displayName: displayName)
        try await loadAdmins()
    }

    func revoke(_ admin: AdminAccount) async throws {
        try await cloud.revokeAdmin(userRecordName: admin.userRecordName)
        try await loadAdmins()
    }

    #if DEBUG
    /// Development bootstrap: makes the current account the first admin.
    /// Only works while the CloudKit *development* environment still allows
    /// authenticated users to create records (the default before you lock
    /// down security roles).
    func bootstrapSelfAsAdmin() async throws {
        guard let userRecordName else { return }
        try await cloud.approveAdmin(userRecordName: userRecordName, displayName: "Owner")
        await refresh()
    }
    #endif

    // MARK: Content editing

    static func newID(_ prefix: String) -> String {
        prefix + "_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
    }

    func save(_ subject: Subject, in content: ContentStore) async throws {
        try await cloud.save([CloudKitService.record(for: subject)])
        content.upsert(subject)
    }

    func save(_ folder: Folder, in content: ContentStore) async throws {
        try await cloud.save([CloudKitService.record(for: folder)])
        content.upsert(folder)
    }

    func save(_ set: FlashcardSet, in content: ContentStore) async throws {
        try await cloud.save([CloudKitService.record(for: set)])
        content.upsert(set)
    }

    /// Deletes a subject with all of its folders, sets and cards.
    func delete(_ subject: Subject, in content: ContentStore) async throws {
        let sets = content.sets(in: subject, includeUnpublished: true)
        let cardIDs = sets.flatMap { content.cards(in: $0) }.map(\.id)
        let ids = cardIDs + sets.map(\.id) + content.folders(in: subject).map(\.id) + [subject.id]
        try await cloud.delete(ids)
        content.removeSubject(subject.id)
    }

    /// Deletes a folder. Its sets are kept and moved to the subject's top level.
    func delete(_ folder: Folder, in content: ContentStore) async throws {
        var moved = content.allSets.filter { $0.folderID == folder.id }
        for i in moved.indices { moved[i].folderID = nil }
        try await cloud.save(moved.map(CloudKitService.record(for:)))
        try await cloud.delete([folder.id])
        content.removeFolder(folder.id)
    }

    /// Deletes a set and all of its cards.
    func delete(_ set: FlashcardSet, in content: ContentStore) async throws {
        try await cloud.delete(content.cards(in: set).map(\.id) + [set.id])
        content.removeSet(set.id)
    }

    /// Bulk-deletes cards (and clears any cover that pointed at them).
    func deleteCards(_ ids: Set<String>, in content: ContentStore) async throws {
        try await cloud.delete(Array(ids))
        content.removeCards(ids)
        for var set in content.allSets where set.coverCardID.map(ids.contains) == true {
            set.coverCardID = nil
            try await save(set, in: content)
        }
        for var subject in content.subjects where subject.coverCardID.map(ids.contains) == true {
            subject.coverCardID = nil
            try await save(subject, in: content)
        }
    }

    /// Uploads paired card images in batches. Re-using a number replaces that card.
    func upload(_ pairs: [CardImportPair], to set: FlashcardSet, in content: ContentStore,
                progress: @escaping (Int) -> Void) async throws {
        let records = pairs.compactMap { pair -> CKRecord? in
            guard let q = pair.question, let a = pair.answer else { return nil }
            return CloudKitService.cardRecord(setID: set.id, number: pair.number, question: q, answer: a,
                                              questionCY: pair.questionCY, answerCY: pair.answerCY)
        }
        // ~2 images per card at roughly 100–300 KB each: 20 cards per request.
        try await cloud.save(records, batchSize: 20, progress: progress)
        // Stamp a fresh version so cached images of replaced cards are refreshed.
        let stamp = Int(Date.now.timeIntervalSince1970)
        content.upsert(cards: pairs.filter(\.isComplete).map { pair in
            Flashcard(id: CloudKitService.cardID(setID: set.id, number: pair.number), setID: set.id,
                      number: pair.number, order: pair.number,
                      question: .cloudImage(hasWelsh: pair.questionCY != nil),
                      answer: .cloudImage(hasWelsh: pair.answerCY != nil), version: stamp)
        })
    }
}
