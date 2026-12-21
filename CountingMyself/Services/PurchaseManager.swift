import Foundation
import StoreKit

/// A product as shown on the paywall: its identifier and localised price.
struct StoreOffer: Equatable {
    let id: String
    let displayPrice: String
}

/// The result of asking StoreKit to buy the Pro unlock, in app terms.
enum StorePurchaseResult: Equatable {
    case verified(productID: String)
    case userCancelled
    case pending
    case unverified
}

/// A change to an owned transaction, forwarded from StoreKit.
struct StoreTransactionUpdate: Equatable {
    let productID: String
    let revoked: Bool
}

/// The small slice of StoreKit that `PurchaseManager` depends on. Keeping it
/// behind a protocol means the purchase flow can be tested with a fake in unit
/// tests (simulators don't reliably host a StoreKit test session) while the app
/// always uses `LiveStoreClient`.
@MainActor
protocol StoreClient: AnyObject {
    func loadOffer(id: String) async throws -> StoreOffer?
    func purchase() async throws -> StorePurchaseResult
    func sync() async throws
    func currentEntitlementProductIDs() async -> [String]
    func updates() -> AsyncStream<StoreTransactionUpdate>
}

/// StoreKit 2 implementation. Product ID: com.countingmyself.pro
/// (non-consumable). For local testing the shared schemes reference
/// Config/Products.storekit, so the purchase sheet works in the simulator
/// without App Store Connect.
@MainActor
final class LiveStoreClient: StoreClient {
    private var product: Product?

    func loadOffer(id: String) async throws -> StoreOffer? {
        if product == nil || product?.id != id {
            let products = try await Product.products(for: [id])
            product = products.first { $0.id == id }
        }
        guard let product else { return nil }
        return StoreOffer(id: product.id, displayPrice: product.displayPrice)
    }

    func purchase() async throws -> StorePurchaseResult {
        guard let product else { return .unverified }
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            switch verification {
            case .verified(let transaction):
                let productID = transaction.productID
                await transaction.finish()
                return .verified(productID: productID)
            case .unverified:
                return .unverified
            }
        case .userCancelled:
            return .userCancelled
        case .pending:
            return .pending
        @unknown default:
            return .unverified
        }
    }

    func sync() async throws {
        try await AppStore.sync()
    }

    func currentEntitlementProductIDs() async -> [String] {
        var found: [String] = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.revocationDate == nil {
                found.append(transaction.productID)
            }
        }
        return found
    }

    func updates() -> AsyncStream<StoreTransactionUpdate> {
        AsyncStream { continuation in
            let task = Task {
                for await result in Transaction.updates {
                    guard case .verified(let transaction) = result else { continue }
                    await transaction.finish()
                    continuation.yield(
                        StoreTransactionUpdate(
                            productID: transaction.productID,
                            revoked: transaction.revocationDate != nil
                        )
                    )
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

/// StoreKit 2 manager for the one-time "Counting Myself Pro" unlock.
@MainActor
@Observable
final class PurchaseManager {
    enum PurchaseOutcome: Equatable {
        case unlocked
        case cancelled
        case pending
        case failed(String)
    }

    static let productID = "com.countingmyself.pro"
    private static let cacheKey = "counting.proUnlocked"

    /// The separate Paid build scheme compiles with `PRO_BUILD`, which ships
    /// Pro unlocked from the first launch and makes no StoreKit calls.
    static var isPaidBuild: Bool {
        #if PRO_BUILD
        return true
        #else
        return false
        #endif
    }

    private(set) var offer: StoreOffer?
    private(set) var isUnlocked: Bool
    private(set) var isLoadingProduct = false
    private(set) var isPurchasing = false
    private(set) var isRestoring = false
    private(set) var lastError: String?

    #if DEBUG
    /// Set by the `--pro` launch argument so screenshots and UI tests can
    /// exercise the unlocked experience without a StoreKit purchase.
    var debugUnlocked = false
    #endif

    @ObservationIgnored private let store: StoreClient
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    var isPro: Bool {
        #if PRO_BUILD
        return true
        #elseif DEBUG
        return isUnlocked || debugUnlocked
        #else
        return isUnlocked
        #endif
    }

    var displayPrice: String {
        offer?.displayPrice ?? "$1.99"
    }

    init(store: StoreClient? = nil, defaults: UserDefaults = .standard) {
        self.store = store ?? LiveStoreClient()
        self.defaults = defaults
        if Self.isPaidBuild {
            isUnlocked = true
        } else {
            isUnlocked = defaults.bool(forKey: Self.cacheKey)
            updatesTask = observeTransactionUpdates()
            Task { [weak self] in
                await self?.refreshEntitlements()
                await self?.loadProduct()
            }
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    func loadProduct() async {
        if Self.isPaidBuild { return }
        guard offer == nil, !isLoadingProduct else { return }
        isLoadingProduct = true
        defer { isLoadingProduct = false }
        do {
            offer = try await store.loadOffer(id: Self.productID)
            // A failed load is not surfaced until the user actually tries to
            // buy; the paywall keeps showing the fallback price meanwhile.
        } catch {
            offer = nil
        }
    }

    func purchase() async -> PurchaseOutcome {
        if isPro { return .unlocked }

        isPurchasing = true
        lastError = nil
        defer { isPurchasing = false }

        if offer == nil {
            await loadProduct()
        }
        guard offer != nil else {
            let message = "Couldn't reach the App Store to load the Pro unlock. Check your connection and try again."
            lastError = message
            return .failed(message)
        }

        do {
            switch try await store.purchase() {
            case .verified(let productID):
                guard productID == Self.productID else {
                    let message = "The purchase didn't complete. Please try again."
                    lastError = message
                    return .failed(message)
                }
                setUnlocked(true)
                return .unlocked
            case .userCancelled:
                return .cancelled
            case .pending:
                return .pending
            case .unverified:
                let message = "The purchase couldn't be verified. Try Restore Purchases."
                lastError = message
                return .failed(message)
            }
        } catch {
            let message = "The purchase didn't complete. Please try again."
            lastError = message
            return .failed(message)
        }
    }

    @discardableResult
    func restore() async -> Bool {
        if isPro { return true }
        isRestoring = true
        lastError = nil
        defer { isRestoring = false }

        do {
            try await store.sync()
        } catch {
            // syncing throws if the user cancels the sign-in sheet; still check
            // current entitlements below.
        }
        await refreshEntitlements()
        if !isUnlocked {
            lastError = "No previous purchase was found for this Apple Account."
        }
        return isUnlocked
    }

    func refreshEntitlements() async {
        if Self.isPaidBuild {
            setUnlocked(true)
            return
        }
        let productIDs = await store.currentEntitlementProductIDs()
        if productIDs.contains(Self.productID) {
            setUnlocked(true)
        }
        // A cached unlock is kept while offline; revocations arrive through
        // Transaction.updates and clear it there.
    }

    private func observeTransactionUpdates() -> Task<Void, Never> {
        let updates = store.updates()
        return Task { [weak self] in
            for await update in updates {
                guard let self else { return }
                guard update.productID == Self.productID else { continue }
                self.setUnlocked(!update.revoked)
            }
        }
    }

    private func setUnlocked(_ value: Bool) {
        guard isUnlocked != value else { return }
        isUnlocked = value
        defaults.set(value, forKey: Self.cacheKey)
        if value { lastError = nil }
    }

    #if DEBUG
    func setDebugUnlocked(_ value: Bool) {
        debugUnlocked = value
    }
    #endif
}
