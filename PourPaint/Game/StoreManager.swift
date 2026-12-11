import Foundation
import Combine
import StoreKit

/// StoreKit 2 purchases. Everything goes through Apple — no external
/// billing, no web links. Works offline for owned entitlements (persisted
/// locally); purchases themselves need a network connection to Apple.
final class StoreManager: ObservableObject {
    static let shared = StoreManager()

    // Product IDs — these MUST match the products created in App Store Connect.
    static let removeAdsID = "app.pourpaint.game.removeads"                  // non-consumable, $4.99
    static let extraPoursPackID = "app.pourpaint.game.boosters.extrapours10" // consumable, $0.99

    static let allProductIDs = [removeAdsID, extraPoursPackID]

    /// Purchases are DISABLED until Henry explicitly enables
    /// them (r3, grant path r4): purchase() and
    /// restorePurchases() early-return before any StoreKit
    /// call, requestProducts() does not load products, the
    /// Settings store sections are hidden, and — r4, r7
    /// Claude D-6 — a verified transaction arriving outside
    /// purchase() (promoted IAP, Ask-to-Buy approval,
    /// cross-device, unfinished) does NOT grant while
    /// disabled: consumables are left unfinished so they can
    /// deliver if purchases are ever enabled, the
    /// non-consumable is finished without applying (its
    /// entitlement, if genuinely owned, still surfaces via
    /// the entitlement READ below — reads stay live so prior
    /// ownership is preserved, they create no new grant).
    /// Revocations are always processed. Stars are never
    /// sold either way. Flip to true only on Henry's go.
    static let purchasesEnabled = false

    /// One Extra Pours refill adds +2 pours to the current level.
    static let poursPerRefill = 2
    static let refillsPerPack = 10

    @Published private(set) var removeAds = false
    @Published private(set) var extraPoursCount = 0
    @Published private(set) var products: [Product] = []
    @Published var purchaseInProgress = false
    @Published var lastError: String?
    @Published private(set) var loadingProducts = false
    @Published private(set) var statusMessage: String?
    private var ledger = PaintPurchaseLedger()
    private var ledgerUnavailable = false
    @MainActor private var entitlementRevision: UInt64 = 0
    private let ledgerURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PourPaint/purchase-ledger.json")

    private var updateListener: Task<Void, Error>?

    private enum Keys {
        static let removeAds = "pourpaint.store.removeAds"
        static let extraPours = "pourpaint.store.extraPours"
    }

    private init() {
        let d = UserDefaults.standard
        removeAds = d.bool(forKey: Keys.removeAds)
        if FileManager.default.fileExists(atPath: ledgerURL.path) {
            do {
                let saved = try JSONDecoder().decode(PaintPurchaseLedger.self, from: Data(contentsOf: ledgerURL))
                guard saved.refills >= 0 else { throw StoreError.failedPersistence }
                ledger = saved
            } catch {
                ledgerUnavailable = true
                statusMessage = "Your purchase inventory could not be read. Purchases are paused to protect it. Please retry after restarting the app."
            }
        } else {
            ledger.refills = max(0, d.integer(forKey: Keys.extraPours))
        }
        extraPoursCount = ledger.refills
        // Listen for transactions that complete outside the app
        // (e.g. approved on another device, Ask to Buy, refunds).
        updateListener = Task.detached { [weak self] in
            for await result in Transaction.updates {
                await self?.handleUpdate(result)
            }
        }
        Task {
            for await result in Transaction.unfinished { await handleUpdate(result) }
        }
        Task { await refreshEntitlements() }
    }

    // MARK: - Products

    @MainActor
    func requestProducts() async {
        // r4: no product loading while purchases are disabled —
        // the store UI is hidden, so prices have nowhere to show.
        guard Self.purchasesEnabled else { return }
        guard !loadingProducts else { return }
        guard !ledgerUnavailable else { return }
        loadingProducts = true
        defer { loadingProducts = false }
        do {
            products = try await Product.products(for: Self.allProductIDs)
            statusMessage = products.count < Self.allProductIDs.count
                ? "Some purchases are unavailable. You can still play every level for free." : nil
        } catch {
            lastError = "Couldn't load store products. Check your connection and try again."
        }
    }

    func product(for id: String) -> Product? {
        products.first { $0.id == id }
    }

    var removeAdsProduct: Product? { product(for: Self.removeAdsID) }
    var extraPoursPackProduct: Product? { product(for: Self.extraPoursPackID) }

    // MARK: - Purchase

    @MainActor
    func purchase(_ product: Product) async {
        guard Self.purchasesEnabled else {
            statusMessage = "Purchases are not available yet. You can play every level for free."
            return
        }
        guard !purchaseInProgress else { return }
        guard !ledgerUnavailable else {
            lastError = "Purchase inventory is unavailable. Restart the app before trying again."
            return
        }
        purchaseInProgress = true
        statusMessage = nil
        lastError = nil
        defer { purchaseInProgress = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                try await handleVerified(verification)
                lastError = nil
            case .userCancelled:
                statusMessage = "Purchase cancelled. You were not charged."
            case .pending:
                statusMessage = "Awaiting App Store approval. Content will arrive when approved."
            @unknown default:
                break
            }
        } catch {
            if lastError == nil { lastError = "Purchase failed. Please try again." }
        }
    }

    @MainActor
    func restorePurchases() async {
        guard Self.purchasesEnabled else {
            statusMessage = "Purchases are not available yet. You can play every level for free."
            return
        }
        guard !purchaseInProgress else { return }
        purchaseInProgress = true
        defer { purchaseInProgress = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            statusMessage = removeAds ? "Remove Ads restored." : "No Remove Ads purchase found for this Apple account."
        } catch {
            lastError = "Couldn't reach the App Store. Check your connection and try again."
        }
    }

    // MARK: - Boosters

    /// Consumes one owned Extra Pours refill. Returns false if none owned.
    @MainActor
    func consumeExtraPours() -> Bool {
        guard !ledgerUnavailable else { return false }
        var updated = ledger
        guard updated.consume(), persist(updated) else { return false }
        return true
    }

    // MARK: - Verification & entitlements

    private func handleUpdate(_ result: VerificationResult<Transaction>) async {
        do {
            try await handleVerified(result)
        } catch {
            // Unverified transactions are ignored — never grant on them.
        }
    }

    private func handleVerified(_ verification: VerificationResult<Transaction>) async throws {
        switch verification {
        case .verified(let transaction):
            // r4 grant gate: while purchases are disabled, a
            // grant transaction (no revocation) for a known
            // product is not applied. Consumable: leave it
            // UNFINISHED — StoreKit redelivers unfinished
            // transactions, so it can grant if purchases are
            // ever enabled, and finishing it here would
            // destroy paid content. Non-consumable: finish it
            // (ownership lives in currentEntitlements, read
            // live by refreshEntitlements; an unfinished
            // non-consumable would redeliver forever).
            // Revocations fall through and are always applied.
            if !Self.purchasesEnabled,
               transaction.revocationDate == nil,
               Self.allProductIDs.contains(transaction.productID) {
                if transaction.productID == Self.extraPoursPackID {
                    return
                }
                await transaction.finish()
                return
            }
            try await MainActor.run { try self.apply(transaction) }
            if transaction.productID == Self.removeAdsID, transaction.revocationDate != nil {
                // An old refunded purchase may arrive after a newer repurchase.
                // Reconcile all current entitlements instead of letting the old
                // event permanently revoke the newer valid ownership.
                await refreshEntitlements()
            }
            await transaction.finish()
        case .unverified:
            throw StoreError.failedVerification
        }
    }

    @MainActor
    private func apply(_ transaction: Transaction) throws {
        // Defence in depth (r4): handleVerified already gates
        // grants while purchases are disabled; apply() refuses
        // them too, so no future caller can grant by accident.
        // Revocations (revocationDate != nil) always process.
        if !Self.purchasesEnabled, transaction.revocationDate == nil,
           Self.allProductIDs.contains(transaction.productID) {
            return
        }
        if transaction.productID == Self.removeAdsID { entitlementRevision &+= 1 }
        if Self.allProductIDs.contains(transaction.productID), transaction.revocationDate != nil {
            // Preserve refund evidence before finish, so a stale delivery can
            // never grant the same transaction after an app relaunch.
            if transaction.productID == Self.removeAdsID {
                removeAds = false
                UserDefaults.standard.set(false, forKey: Keys.removeAds)
            }
            guard !ledgerUnavailable else { throw StoreError.failedPersistence }
            var updated = ledger
            if updated.recordRevocation(id: transaction.id) {
                guard persist(updated) else { throw StoreError.failedPersistence }
            }
            return
        }
        switch transaction.productID {
        case Self.removeAdsID:
            guard !ledgerUnavailable else { throw StoreError.failedPersistence }
            removeAds = ledger.revokedIDs?.contains(transaction.id) != true
            UserDefaults.standard.set(removeAds, forKey: Keys.removeAds)
        case Self.extraPoursPackID:
            guard !ledgerUnavailable else { throw StoreError.failedPersistence }
            var updated = ledger
            if updated.grant(id: transaction.id, quantity: Self.refillsPerPack,
                             revoked: transaction.revocationDate != nil) {
                guard persist(updated) else { throw StoreError.failedPersistence }
            }
        default:
            break
        }
    }

    @MainActor
    private func persist(_ updated: PaintPurchaseLedger) -> Bool {
        do { try updated.write(to: ledgerURL) }
        catch {
            lastError = "Purchase inventory could not be saved. Please free storage and retry."
            return false
        }
        ledger = updated
        extraPoursCount = updated.refills
        return true
    }

    /// Re-reads current entitlements (covers restores and refunds).
    /// Revoked remove-ads (refund) clears the flag so ads return.
    func refreshEntitlements() async {
        let revision = await MainActor.run { self.entitlementRevision }
        var entitlementIDs: [UInt64] = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.removeAdsID,
               transaction.revocationDate == nil {
                entitlementIDs.append(transaction.id)
            }
        }
        let snapshot = entitlementIDs
        let changed = await MainActor.run { () -> Bool in
            // A newer verified grant/refund must win over this older snapshot.
            guard self.entitlementRevision == revision else { return false }
            let entitled = snapshot.contains { self.ledger.revokedIDs?.contains($0) != true }
            let changed = (self.removeAds != entitled)
            self.removeAds = entitled
            UserDefaults.standard.set(entitled, forKey: Keys.removeAds)
            return changed
        }
        _ = changed
    }
}

enum StoreError: Error {
    case failedVerification
    case failedPersistence
}
