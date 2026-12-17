import Foundation
import Observation
import StoreKit

/// Product identifiers. Set/folder/subject unlocks are non-consumables;
/// All-Access is an auto-renewable monthly subscription. Create matching
/// products in App Store Connect (or the bundled StoreKit configuration file).
enum ProductID {
    static let prefix = "com.cofiolearn."
    static let allAccess = prefix + "allaccess.monthly"
    static let subscriptionGroup = "CofioLearn All-Access"

    static func set(_ set: FlashcardSet) -> String { prefix + "set." + clean(set.id) }
    static func folder(_ folderID: String) -> String { prefix + "folder." + clean(folderID) }
    static func subject(_ subjectID: String) -> String { prefix + "subject." + clean(subjectID) }

    /// App Store product IDs allow only letters, digits, "_" and ".".
    private static func clean(_ s: String) -> String {
        String(s.map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : "_" })
    }
}

/// Why the user can see a set — used for the "Unlocked via…" label.
enum AccessReason {
    case allAccess, subject, folder, set, freeSet

    var label: LocalizedStringResource {
        switch self {
        case .allAccess: "All-Access"
        case .subject: "Subject access"
        case .folder: "Folder access"
        case .set: "Set purchased"
        case .freeSet: "Free set"
        }
    }
}

/// Wraps StoreKit 2: loads products, tracks verified entitlements, and
/// answers the same access questions the web app's `access.js` did.
@Observable
final class StoreManager {
    private(set) var products: [String: Product] = [:]
    private(set) var ownedProductIDs: Set<String> = []
    private(set) var isLoadingProducts = false

    /// Developer override for testing paid features without StoreKit.
    var debugUnlockAll: Bool {
        didSet { UserDefaults.standard.set(debugUnlockAll, forKey: "debugUnlockAll") }
    }

    private var updatesTask: Task<Void, Never>?

    init() {
        #if DEBUG
        debugUnlockAll = UserDefaults.standard.bool(forKey: "debugUnlockAll")
        #else
        debugUnlockAll = false
        #endif
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
    }

    // MARK: Loading

    func loadProducts(for content: ContentStore) async {
        var ids: Set<String> = [ProductID.allAccess]
        for set in content.sets {
            ids.insert(ProductID.set(set))
            ids.insert(ProductID.subject(set.subjectID))
            if let folderID = set.folderID { ids.insert(ProductID.folder(folderID)) }
        }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        if let loaded = try? await Product.products(for: ids) {
            products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        }
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var owned: Set<String> = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.revocationDate == nil {
                owned.insert(t.productID)
            }
        }
        ownedProductIDs = owned
    }

    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlements()
    }

    /// Call after `@Environment(\.purchase)` returns a result.
    func handle(_ result: Product.PurchaseResult) async -> Bool {
        switch result {
        case .success(let verification):
            if case .verified(let transaction) = verification {
                await transaction.finish()
                await refreshEntitlements()
                return true
            }
            return false
        default:
            return false
        }
    }

    // MARK: Access rules (ported from access.js)

    var hasAllAccess: Bool { debugUnlockAll || ownedProductIDs.contains(ProductID.allAccess) }

    func ownsSubject(_ subjectID: String) -> Bool {
        hasAllAccess || ownedProductIDs.contains(ProductID.subject(subjectID))
    }

    func ownsFolder(_ folder: Folder) -> Bool {
        ownsSubject(folder.subjectID) || ownedProductIDs.contains(ProductID.folder(folder.id))
    }

    private func ownsFolder(of set: FlashcardSet) -> Bool {
        guard let folderID = set.folderID else { return false }
        return ownedProductIDs.contains(ProductID.folder(folderID))
    }

    /// Purchase-based access only (excludes the free set).
    func hasPurchasedAccess(_ set: FlashcardSet) -> Bool {
        ownsSubject(set.subjectID) || ownsFolder(of: set) || ownedProductIDs.contains(ProductID.set(set))
    }

    /// Full card access: purchased, all-access, or the folder's free set.
    func hasSetAccess(_ set: FlashcardSet, content: ContentStore) -> Bool {
        hasPurchasedAccess(set) || content.isFreeSet(set)
    }

    /// AI tutor: included with set, subject, or all-access — not folder purchases or the free set.
    func hasTutorAccess(_ set: FlashcardSet) -> Bool {
        ownsSubject(set.subjectID) || ownedProductIDs.contains(ProductID.set(set))
    }

    func accessReason(_ set: FlashcardSet, content: ContentStore) -> AccessReason? {
        if hasAllAccess { return .allAccess }
        if ownsSubject(set.subjectID) { return .subject }
        if ownsFolder(of: set) { return .folder }
        if ownedProductIDs.contains(ProductID.set(set)) { return .set }
        if content.isFreeSet(set) { return .freeSet }
        return nil
    }

    /// Localised StoreKit price, falling back to the admin-set GBP price.
    /// Note: the amount actually charged is the App Store Connect price for the
    /// product, so keep the two in sync when an admin changes a price.
    func price(for id: String, fallback: Double) -> String {
        products[id]?.displayPrice ?? formatGBP(fallback)
    }
}
