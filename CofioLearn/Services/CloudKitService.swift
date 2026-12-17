import Foundation
import CloudKit

/// All CloudKit access for CofioLearn. Course content lives in the container's
/// **public** database: everyone can read it, and only accounts holding the
/// "Admin" security role (set in the CloudKit Console) can write to it.
final class CloudKitService {
    static let shared = CloudKitService()

    /// Change this to match the iCloud container in Signing & Capabilities.
    static let containerIdentifier = "iCloud.com.cofiolearn.app"

    enum RecordType {
        static let subject = "Subject"
        static let folder = "Folder"
        static let set = "FlashcardSet"
        static let card = "Flashcard"
        static let admin = "Admin"
    }

    /// CloudKit is compiled in only when the `CLOUDKIT` Swift flag is set.
    /// To turn it on (needs a paid Apple Developer team):
    ///   1. Signing & Capabilities → choose your Team.
    ///   2. Build Settings → Code Signing Entitlements → `CofioLearn/CofioLearn.entitlements`.
    ///   3. Build Settings → Active Compilation Conditions → add `CLOUDKIT` (Debug and Release).
    /// Without it the app runs on the bundled demo content — creating a
    /// `CKContainer` without the iCloud entitlement crashes at launch.
    static var isEnabled: Bool {
        #if CLOUDKIT
        true
        #else
        false
        #endif
    }

    /// Thrown by every call when CloudKit is disabled for this build.
    struct NotConfigured: LocalizedError {
        var errorDescription: String? {
            String(localized: "iCloud isn't set up for this build. Choose a development team in Signing & Capabilities to use CloudKit.")
        }
    }

    /// Created on first use, never at launch, so a misconfigured container
    /// can't take the whole app down.
    private var _container: CKContainer?
    var container: CKContainer {
        get throws {
            guard Self.isEnabled else { throw NotConfigured() }
            if let _container { return _container }
            let made = CKContainer(identifier: Self.containerIdentifier)
            _container = made
            return made
        }
    }
    var database: CKDatabase {
        get throws { try container.publicCloudDatabase }
    }

    // MARK: - Reading the catalogue

    /// Fetches every subject, folder, set and card (card metadata only — the
    /// PNG assets are downloaded on demand by `CardImageStore`).
    func fetchCatalogue() async throws -> Catalogue {
        async let subjects = fetchAll(RecordType.subject, keys: nil)
        async let folders = fetchAll(RecordType.folder, keys: nil)
        async let sets = fetchAll(RecordType.set, keys: nil)
        async let cards = fetchAll(RecordType.card, keys: Self.cardMetadataKeys)
        return try await Catalogue(
            subjects: subjects.compactMap(Self.subject(from:)),
            folders: folders.compactMap(Self.folder(from:)),
            sets: sets.compactMap(Self.set(from:)),
            miniSets: [],
            cards: cards.compactMap(Self.card(from:))
        )
    }

    private func fetchAll(_ type: String, keys: [CKRecord.FieldKey]?) async throws -> [CKRecord] {
        let query = CKQuery(recordType: type, predicate: NSPredicate(value: true))
        var records: [CKRecord] = []
        var (results, cursor) = try await database.records(matching: query, desiredKeys: keys)
        records += results.compactMap { try? $0.1.get() }
        while let next = cursor {
            (results, cursor) = try await database.records(continuingMatchFrom: next, desiredKeys: keys)
            records += results.compactMap { try? $0.1.get() }
        }
        return records
    }

    // MARK: - Card images

    /// Downloads one image asset for a card and returns its temporary file URL.
    func downloadImage(cardID: String, side: CardSide, welsh: Bool) async throws -> URL? {
        let key = Self.assetKey(side, welsh: welsh)
        let result = try await database.records(for: [CKRecord.ID(recordName: cardID)], desiredKeys: [key])
        guard let record = try result[CKRecord.ID(recordName: cardID)]?.get() else { return nil }
        return (record[key] as? CKAsset)?.fileURL
    }

    static func assetKey(_ side: CardSide, welsh: Bool) -> String {
        "\(side == .question ? "questionImage" : "answerImage")\(welsh ? "_cy" : "")"
    }

    // MARK: - Writing (admins only — enforced server-side by security roles)

    /// Saves records in batches (CloudKit allows up to 400 per request; image
    /// batches are kept smaller to stay within request-size limits).
    func save(_ records: [CKRecord], batchSize: Int = 200, progress: ((Int) -> Void)? = nil) async throws {
        var done = 0
        for start in stride(from: 0, to: records.count, by: batchSize) {
            let batch = Array(records[start..<min(start + batchSize, records.count)])
            let (saveResults, _) = try await database.modifyRecords(saving: batch, deleting: [], savePolicy: .allKeys, atomically: false)
            for (_, result) in saveResults { _ = try result.get() }
            done += batch.count
            progress?(done)
        }
    }

    func delete(_ ids: [String]) async throws {
        let recordIDs = ids.map { CKRecord.ID(recordName: $0) }
        for start in stride(from: 0, to: recordIDs.count, by: 400) {
            let batch = Array(recordIDs[start..<min(start + 400, recordIDs.count)])
            let (_, deleteResults) = try await database.modifyRecords(saving: [], deleting: batch, savePolicy: .allKeys, atomically: false)
            for (_, result) in deleteResults {
                do { try result.get() } catch let error as CKError where error.code == .unknownItem { continue }
            }
        }
    }

    // MARK: - Accounts & admin approval

    func accountStatus() async -> CKAccountStatus {
        (try? await container.accountStatus()) ?? .couldNotDetermine
    }

    func currentUserRecordName() async throws -> String {
        try await container.userRecordID().recordName
    }

    static func adminRecordID(for userRecordName: String) -> CKRecord.ID {
        CKRecord.ID(recordName: "admin-\(userRecordName)")
    }

    func isApprovedAdmin(_ userRecordName: String) async throws -> Bool {
        do {
            _ = try await database.record(for: Self.adminRecordID(for: userRecordName))
            return true
        } catch let error as CKError where error.code == .unknownItem {
            return false
        }
    }

    func fetchAdmins() async throws -> [AdminAccount] {
        try await fetchAll(RecordType.admin, keys: nil).compactMap { record in
            guard let id = record["userRecordName"] as? String else { return nil }
            return AdminAccount(userRecordName: id, displayName: record["displayName"] as? String ?? "",
                                approvedAt: record.creationDate)
        }
    }

    func approveAdmin(userRecordName: String, displayName: String) async throws {
        let record = CKRecord(recordType: RecordType.admin, recordID: Self.adminRecordID(for: userRecordName))
        record["userRecordName"] = userRecordName
        record["displayName"] = displayName
        try await save([record])
    }

    func revokeAdmin(userRecordName: String) async throws {
        try await delete([Self.adminRecordID(for: userRecordName).recordName])
    }
}

struct AdminAccount: Identifiable, Hashable {
    var userRecordName: String
    var displayName: String
    var approvedAt: Date?
    var id: String { userRecordName }
}

// MARK: - Record mapping

extension CloudKitService {
    static let cardMetadataKeys: [CKRecord.FieldKey] = [
        "setID", "number", "order", "subtopic", "subtopic_cy", "welshQuestion", "welshAnswer",
    ]

    private static func bilingual(_ record: CKRecord, _ key: String) -> Bilingual {
        Bilingual(record[key] as? String ?? "", cy: (record[key + "_cy"] as? String).flatMap { $0.isEmpty ? nil : $0 })
    }

    private static func put(_ value: Bilingual, _ key: String, in record: CKRecord) {
        record[key] = value.en
        record[key + "_cy"] = value.cy ?? ""
    }

    private static func int(_ record: CKRecord, _ key: String, default value: Int = 0) -> Int {
        (record[key] as? Int64).map(Int.init) ?? (record[key] as? Int) ?? value
    }

    private static func optionalString(_ record: CKRecord, _ key: String) -> String? {
        (record[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    // Subject

    static func subject(from r: CKRecord) -> Subject? {
        Subject(id: r.recordID.recordName, name: bilingual(r, "name"),
                examBoard: r["examBoard"] as? String ?? "", level: r["level"] as? String ?? "GCSE",
                summary: bilingual(r, "summary"), colorHex: r["colorHex"] as? String ?? "#475569",
                symbol: r["symbol"] as? String ?? "book.closed.fill", price: r["price"] as? Double ?? 6.99,
                order: int(r, "order"), coverCardID: optionalString(r, "coverCardID"))
    }

    static func record(for s: Subject) -> CKRecord {
        let r = CKRecord(recordType: RecordType.subject, recordID: CKRecord.ID(recordName: s.id))
        put(s.name, "name", in: r)
        put(s.summary, "summary", in: r)
        r["examBoard"] = s.examBoard
        r["level"] = s.level
        r["colorHex"] = s.colorHex
        r["symbol"] = s.symbol
        r["price"] = s.price
        r["order"] = Int64(s.order)
        r["coverCardID"] = s.coverCardID ?? ""
        return r
    }

    // Folder

    static func folder(from r: CKRecord) -> Folder? {
        guard let subjectID = r["subjectID"] as? String else { return nil }
        return Folder(id: r.recordID.recordName, subjectID: subjectID, name: bilingual(r, "name"),
                      order: int(r, "order"), symbol: r["symbol"] as? String ?? "folder.fill",
                      price: r["price"] as? Double ?? 4.99)
    }

    static func record(for f: Folder) -> CKRecord {
        let r = CKRecord(recordType: RecordType.folder, recordID: CKRecord.ID(recordName: f.id))
        r["subjectID"] = f.subjectID
        put(f.name, "name", in: r)
        r["order"] = Int64(f.order)
        r["symbol"] = f.symbol
        r["price"] = f.price
        return r
    }

    // Set

    static func set(from r: CKRecord) -> FlashcardSet? {
        guard let subjectID = r["subjectID"] as? String else { return nil }
        return FlashcardSet(id: r.recordID.recordName, subjectID: subjectID, folderID: optionalString(r, "folderID"),
                            name: bilingual(r, "name"), summary: bilingual(r, "summary"), order: int(r, "order"),
                            freePreviewCount: int(r, "freePreviewCount", default: 5),
                            price: r["price"] as? Double ?? 0.99, published: int(r, "published", default: 1) != 0,
                            coverCardID: optionalString(r, "coverCardID"))
    }

    static func record(for s: FlashcardSet) -> CKRecord {
        let r = CKRecord(recordType: RecordType.set, recordID: CKRecord.ID(recordName: s.id))
        r["subjectID"] = s.subjectID
        r["folderID"] = s.folderID ?? ""
        put(s.name, "name", in: r)
        put(s.summary, "summary", in: r)
        r["order"] = Int64(s.order)
        r["freePreviewCount"] = Int64(s.freePreviewCount)
        r["price"] = s.price
        r["published"] = Int64(s.published ? 1 : 0)
        r["coverCardID"] = s.coverCardID ?? ""
        return r
    }

    // Card

    /// Deterministic record name, so re-uploading "q3/a3" replaces card 3.
    static func cardID(setID: String, number: Int) -> String { "card-\(setID)-\(number)" }

    static func card(from r: CKRecord) -> Flashcard? {
        guard let setID = r["setID"] as? String else { return nil }
        let number = int(r, "number")
        return Flashcard(
            id: r.recordID.recordName, setID: setID, number: number, order: int(r, "order", default: number),
            question: .cloudImage(hasWelsh: int(r, "welshQuestion") != 0),
            answer: .cloudImage(hasWelsh: int(r, "welshAnswer") != 0),
            subtopic: bilingual(r, "subtopic"),
            version: Int(r.modificationDate?.timeIntervalSince1970 ?? 0)
        )
    }

    /// Builds a card record from local PNG files.
    static func cardRecord(setID: String, number: Int, question: URL, answer: URL,
                           questionCY: URL?, answerCY: URL?) -> CKRecord {
        let r = CKRecord(recordType: RecordType.card, recordID: CKRecord.ID(recordName: cardID(setID: setID, number: number)))
        r["setID"] = setID
        r["number"] = Int64(number)
        r["order"] = Int64(number)
        r["questionImage"] = CKAsset(fileURL: question)
        r["answerImage"] = CKAsset(fileURL: answer)
        r["questionImage_cy"] = questionCY.map(CKAsset.init(fileURL:))
        r["answerImage_cy"] = answerCY.map(CKAsset.init(fileURL:))
        r["welshQuestion"] = Int64(questionCY == nil ? 0 : 1)
        r["welshAnswer"] = Int64(answerCY == nil ? 0 : 1)
        return r
    }
}
