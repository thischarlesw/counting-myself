import StoreKit
import XCTest
@testable import CountingMyself

/// A scriptable stand-in for StoreKit so purchase and restore logic can be
/// tested deterministically without a StoreKit test session.
@MainActor
private final class FakeStoreClient: StoreClient {
    enum FakeError: Error { case failed }

    var offerResult: Result<StoreOffer?, Error> = .success(
        StoreOffer(id: PurchaseManager.productID, displayPrice: "$1.99")
    )
    var purchaseResult: Result<StorePurchaseResult, Error> = .success(
        .verified(productID: PurchaseManager.productID)
    )
    var entitlements: [String] = []
    var syncError: Error?

    private(set) var loadCalls = 0
    private(set) var purchaseCalls = 0
    private(set) var syncCalls = 0
    private(set) var entitlementCalls = 0

    private var continuation: AsyncStream<StoreTransactionUpdate>.Continuation?

    func loadOffer(id: String) async throws -> StoreOffer? {
        loadCalls += 1
        return try offerResult.get()
    }

    func purchase() async throws -> StorePurchaseResult {
        purchaseCalls += 1
        return try purchaseResult.get()
    }

    func sync() async throws {
        syncCalls += 1
        if let syncError { throw syncError }
    }

    func currentEntitlementProductIDs() async -> [String] {
        entitlementCalls += 1
        return entitlements
    }

    func updates() -> AsyncStream<StoreTransactionUpdate> {
        AsyncStream { continuation in
            self.continuation = continuation
        }
    }

    func emit(_ update: StoreTransactionUpdate) {
        continuation?.yield(update)
    }
}

@MainActor
final class PurchaseManagerTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var store: FakeStoreClient!

    /// `Config/Products.storekit` at the repository root, resolved from this
    /// source file so the test bundle does not need a copy and the app does
    /// not ship a local StoreKit configuration.
    private static var storeKitConfigURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // CountingMyselfTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repository root
            .appendingPathComponent("Config/Products.storekit")
    }

    override func setUp() {
        super.setUp()
        suiteName = "purchase-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        store = FakeStoreClient()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        store = nil
        super.tearDown()
    }

    private func makeManager() -> PurchaseManager {
        PurchaseManager(store: store, defaults: defaults)
    }

    private func waitUntil(timeout: TimeInterval = 2, _ condition: @escaping @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    private func settle() async {
        try? await Task.sleep(nanoseconds: 60_000_000)
    }

    func testStoreKitConfigurationDeclaresProProduct() throws {
        let data = try Data(contentsOf: Self.storeKitConfigURL)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let products = try XCTUnwrap(root["products"] as? [[String: Any]])
        let product = try XCTUnwrap(products.first { ($0["productID"] as? String) == PurchaseManager.productID })
        XCTAssertEqual(product["type"] as? String, "NonConsumable")
        XCTAssertEqual(product["displayPrice"] as? String, "1.99")
    }

    func testLoadsOfferAndFallsBackToDefaultPrice() async throws {
        let manager = makeManager()
        let loaded = await waitUntil { manager.offer != nil }
        XCTAssertTrue(loaded)
        let offer = try XCTUnwrap(manager.offer)
        XCTAssertEqual(offer.id, PurchaseManager.productID)
        XCTAssertEqual(offer.id, "com.countingmyself.pro")
        XCTAssertEqual(offer.displayPrice, "$1.99")
        XCTAssertEqual(manager.displayPrice, "$1.99")
        XCTAssertNil(manager.lastError, "Loading the product should not report an error")
        XCTAssertFalse(manager.isPro)

        // A failing load is silent until the user tries to buy.
        store.offerResult = .failure(FakeStoreClient.FakeError.failed)
        let failing = makeManager()
        await settle()
        XCTAssertNil(failing.offer)
        XCTAssertNil(failing.lastError)
        XCTAssertEqual(failing.displayPrice, "$1.99")
    }

    func testPurchaseUnlocksProAndPersists() async throws {
        let manager = makeManager()
        let outcome = await manager.purchase()

        XCTAssertEqual(outcome, .unlocked)
        XCTAssertTrue(manager.isUnlocked)
        XCTAssertTrue(manager.isPro)
        XCTAssertFalse(manager.isPurchasing)
        XCTAssertNil(manager.lastError)
        XCTAssertTrue(defaults.bool(forKey: "counting.proUnlocked"))

        // A fresh manager reads the cached unlock synchronously and keeps Pro
        // after refreshing entitlements.
        let reloaded = makeManager()
        XCTAssertTrue(reloaded.isPro)
        await reloaded.refreshEntitlements()
        XCTAssertTrue(reloaded.isUnlocked)
    }

    func testPurchaseFailsHelpfullyWhenProductCannotLoad() async {
        store.offerResult = .failure(FakeStoreClient.FakeError.failed)
        let manager = makeManager()

        let outcome = await manager.purchase()
        guard case .failed(let message) = outcome else {
            return XCTFail("Expected a failed purchase, got \(outcome)")
        }
        XCTAssertTrue(message.contains("App Store"))
        XCTAssertEqual(manager.lastError, message)
        XCTAssertFalse(manager.isPro)
        XCTAssertEqual(store.purchaseCalls, 0)
    }

    func testPurchaseOutcomesCancelledPendingUnverifiedAndError() async {
        let cancel = makeManager()
        store.purchaseResult = .success(.userCancelled)
        let cancelOutcome = await cancel.purchase()
        XCTAssertEqual(cancelOutcome, .cancelled)
        XCTAssertFalse(cancel.isUnlocked)
        XCTAssertNil(cancel.lastError)

        let pending = makeManager()
        store.purchaseResult = .success(.pending)
        let pendingOutcome = await pending.purchase()
        XCTAssertEqual(pendingOutcome, .pending)
        XCTAssertFalse(pending.isUnlocked)

        let unverified = makeManager()
        store.purchaseResult = .success(.unverified)
        let unverifiedOutcome = await unverified.purchase()
        guard case .failed(let unverifiedMessage) = unverifiedOutcome else {
            return XCTFail("Expected unverified purchase to fail")
        }
        XCTAssertTrue(unverifiedMessage.contains("verified"))
        XCTAssertEqual(unverified.lastError, unverifiedMessage)
        XCTAssertFalse(unverified.isUnlocked)

        let wrongProduct = makeManager()
        store.purchaseResult = .success(.verified(productID: "com.example.other"))
        let wrongOutcome = await wrongProduct.purchase()
        guard case .failed = wrongOutcome else {
            return XCTFail("A transaction for another product must not unlock Pro")
        }
        XCTAssertFalse(wrongProduct.isUnlocked)

        let thrown = makeManager()
        store.purchaseResult = .failure(FakeStoreClient.FakeError.failed)
        let thrownOutcome = await thrown.purchase()
        guard case .failed(let thrownMessage) = thrownOutcome else {
            return XCTFail("Expected thrown purchase to fail")
        }
        XCTAssertFalse(thrownMessage.isEmpty)
        XCTAssertFalse(thrown.isUnlocked)
    }

    func testRestoreFindsCompletedPurchaseAndReportsWhenNoneExists() async {
        // First, a purchase marks the entitlement as owned in the store.
        let first = makeManager()
        let purchaseOutcome = await first.purchase()
        XCTAssertEqual(purchaseOutcome, .unlocked)

        // Fresh install: no cached flag, and entitlements are empty while the
        // manager initialises.
        defaults.removeObject(forKey: "counting.proUnlocked")
        store.entitlements = []
        let second = makeManager()
        await settle()
        XCTAssertFalse(second.isUnlocked)

        // StoreKit now has the entitlement. Restore syncs and unlocks Pro.
        store.entitlements = [PurchaseManager.productID]
        let syncedBefore = store.syncCalls
        let restored = await second.restore()
        XCTAssertTrue(restored)
        XCTAssertEqual(store.syncCalls, syncedBefore + 1)
        XCTAssertTrue(second.isUnlocked)
        XCTAssertTrue(second.isPro)
        XCTAssertNil(second.lastError)
        XCTAssertTrue(defaults.bool(forKey: "counting.proUnlocked"))

        // With no entitlement anywhere, restore reports a helpful error even
        // if App Store sync throws (e.g. the sign-in sheet was cancelled).
        defaults.removeObject(forKey: "counting.proUnlocked")
        store.entitlements = []
        let third = makeManager()
        await settle()
        store.syncError = FakeStoreClient.FakeError.failed
        let restoredNothing = await third.restore()
        XCTAssertFalse(restoredNothing)
        XCTAssertFalse(third.isUnlocked)
        XCTAssertEqual(third.lastError, "No previous purchase was found for this Apple Account.")
    }

    func testPurchaseIsNoOpWhenAlreadyUnlocked() async {
        let manager = makeManager()
        let firstOutcome = await manager.purchase()
        let secondOutcome = await manager.purchase()
        XCTAssertEqual(firstOutcome, .unlocked)
        XCTAssertEqual(secondOutcome, .unlocked)
        XCTAssertEqual(store.purchaseCalls, 1, "An unlocked user should not be charged twice")
    }

    func testTransactionUpdatesUnlockAndRevoke() async {
        store.entitlements = []
        let manager = makeManager()
        await settle()
        XCTAssertFalse(manager.isUnlocked)

        store.emit(StoreTransactionUpdate(productID: "com.example.other", revoked: false))
        await settle()
        XCTAssertFalse(manager.isUnlocked, "Updates for other products are ignored")

        store.emit(StoreTransactionUpdate(productID: PurchaseManager.productID, revoked: false))
        let unlocked = await waitUntil { manager.isUnlocked }
        XCTAssertTrue(unlocked)
        XCTAssertTrue(defaults.bool(forKey: "counting.proUnlocked"))

        store.emit(StoreTransactionUpdate(productID: PurchaseManager.productID, revoked: true))
        let revoked = await waitUntil { !manager.isUnlocked }
        XCTAssertTrue(revoked)
        XCTAssertFalse(defaults.bool(forKey: "counting.proUnlocked"))
    }

    func testDebugUnlockFlagDrivesProState() {
        let manager = makeManager()
        XCTAssertFalse(manager.isPro)
        manager.setDebugUnlocked(true)
        XCTAssertTrue(manager.isPro)
        manager.setDebugUnlocked(false)
        XCTAssertFalse(manager.isPro)
    }
}
