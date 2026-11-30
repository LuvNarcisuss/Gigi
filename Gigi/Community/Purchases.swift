import Foundation
import OSLog
import StoreKit
import SwiftUI

struct CoinPack: Decodable, Identifiable {
    let id: Int
    let productID: String
    let quantity: Int
    let amount: Decimal

    static let slots: [CoinPack] = {
        guard let url = Bundle.main.url(forResource: "CoinPacks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let packs = try? JSONDecoder().decode([CoinPack].self, from: data),
              packs.count == 9, Set(packs.map(\.id)) == Set(1...9),
              Set(packs.map(\.productID)).count == 9,
              packs.allSatisfy({ $0.quantity > 0 && $0.amount > 0 && $0.productID.range(of: "^[a-z]{16}$", options: .regularExpression) != nil })
        else { return [] }
        return packs.sorted { $0.id < $1.id }
    }()
}

struct CoinOrderReceipt: Decodable {
    let member: String
    let productID: String
    let coins: Int
    let environment: String
    let transactionID: String?
    let newCredit: Bool?
}

struct WalletEntry: Codable, Identifiable {
    let id: String
    let operation: String
    let coins: Int
    let date: String
}

extension SKProduct {
    var gigiPrice: String? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = priceLocale
        return formatter.string(from: price)
    }
}

@MainActor
final class GigiPurchases: NSObject, ObservableObject {
    enum Catalog { case idle, loading, ready, partial, unavailable, failed, timedOut }

    static let shared = GigiPurchases()
    private let logger = Logger(subsystem: "app.gigi.dance", category: "CoinPurchases")
    @Published private(set) var products: [String: SKProduct] = [:]
    @Published private(set) var catalog = Catalog.idle
    @Published private(set) var preparing = false
    @Published private(set) var pending = false
    @Published private(set) var deferred = false
    #if DEBUG && targetEnvironment(simulator)
    @Published private var simulatorCredits: Int?
    #endif
    @Published private(set) var isLocalSession: Bool = {
        #if DEBUG && targetEnvironment(simulator)
        return SimulatorCoinWallet.enabled
        #else
        return false
        #endif
    }()

    private func paymentToken(for owner: String) -> String {
        #if DEBUG && targetEnvironment(simulator)
        if isLocalSession { return SimulatorCoinWallet.paymentToken(for: owner) }
        #endif
        return owner
    }

    func displayedBalance(in store: GigiStore) -> Decimal? {
        guard store.loadedSnapshot, let owner = store.userID, owner == account else { return nil }
        let balance = Decimal(store.data.balance)
        #if DEBUG && targetEnvironment(simulator)
        guard let simulatorCredits else { return nil }
        return balance + Decimal(simulatorCredits)
        #else
        return balance
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    private func loadSimulatorCredits() {
        guard let account else { simulatorCredits = nil; return }
        do {
            simulatorCredits = try SimulatorCoinWallet.balance(SimulatorCoinWallet.entries(for: account))
        } catch {
            simulatorCredits = nil
            store?.fail("Your wallet could not be read. Open Wallet to retry.")
        }
    }
    #endif

    private weak var store: GigiStore?
    private var account: String?
    #if DEBUG && targetEnvironment(simulator)
    private var recoveringLocalAccounts = Set<String>()
    #endif
    private var observing = false
    private var catalogRequest: SKProductsRequest?
    private var timeout: Task<Void, Never>?
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var submittedProduct: String?
    private var checkoutID: UUID?
    private var verifying = Set<String>()
    private var finishing = Set<ObjectIdentifier>()
    private var reportedIssues = Set<String>()
    private let identifiers = Set(CoinPack.slots.map(\.productID))
    private let queue = SKPaymentQueue.default()

    func start(store: GigiStore) {
        self.store = store
        if account != store.userID {
            account = store.userID
            catalogRequest?.cancel()
            endCatalog(.idle)
            products = [:]
            submittedProduct = nil
            cancelPreparation()
            reportedIssues = []
        }
        #if DEBUG && targetEnvironment(simulator)
        loadSimulatorCredits()
        #endif
        if !observing {
            observing = true
            queue.add(self)
        }
        retryTransactions()
    }

    func loadCatalog() async {
        guard account != nil else { return }
        #if DEBUG && targetEnvironment(simulator)
        if let owner = account { Task { await identifyStoreEnvironment(for: owner) } }
        #endif
        guard !identifiers.isEmpty else { endCatalog(.unavailable); return }
        if catalogRequest == nil {
            let request = SKProductsRequest(productIdentifiers: identifiers)
            catalogRequest = request
            request.delegate = self
            catalog = .loading
            timeout = Task {
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                guard catalogRequest === request else { return }
                request.cancel()
                products = [:]
                endCatalog(.timedOut)
            }
            request.start()
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    #if DEBUG && targetEnvironment(simulator)
    // A launch from the simulator Home Screen may omit Xcode's launch variables.
    private func identifyStoreEnvironment(for owner: String) async {
        guard let result = try? await AppTransaction.shared, case .verified(let app) = result,
              app.bundleID == Bundle.main.bundleIdentifier, owner == account else { return }
        let local = app.environment == .xcode
        if local != isLocalSession {
            isLocalSession = local
            retryTransactions()
        }
    }
    #endif

    private func endCatalog(_ state: Catalog) {
        timeout?.cancel()
        timeout = nil
        catalogRequest?.delegate = nil
        catalogRequest = nil
        catalog = state
        let completed = waiters
        waiters.removeAll()
        completed.forEach { $0.resume() }
    }

    func cancelPreparation() {
        checkoutID = nil
        preparing = false
    }

    func buy(_ pack: CoinPack, price: String, owner: String) {
        guard let store, owner == store.userID, owner == account, !preparing else { return }
        updatePending()
        guard !pending, catalog != .loading, let product = products[pack.productID], product.gigiPrice == price else {
            store.fail("This offer has changed. Select an available coin pack and try again.")
            return
        }
        guard SKPaymentQueue.canMakePayments() else {
            store.fail("Purchases are restricted on this device.")
            return
        }
        let token = paymentToken(for: owner)
        let checkout = UUID()
        checkoutID = checkout
        preparing = true
        Task {
            defer { if checkoutID == checkout { cancelPreparation() } }
            do {
                try await prepare(pack, owner: owner, store: store)
                guard checkoutID == checkout, account == owner, store.userID == owner, paymentToken(for: owner) == token else { return }
                updatePending()
                guard !pending, catalog != .loading, products[pack.productID] === product,
                      SKPaymentQueue.canMakePayments() else {
                    throw ServiceProblem("The offer changed. Select the coin pack again.")
                }
                let payment = SKMutablePayment(product: product)
                payment.applicationUsername = token
                payment.quantity = 1
                submittedProduct = pack.productID
                pending = true
                queue.add(payment)
            } catch {
                if checkoutID == checkout, store.userID == owner {
                    if error is ServiceProblem { store.present(error) }
                    else { store.fail("Checkout is unavailable. Please try again later.") }
                }
            }
        }
    }

    private func prepare(_ pack: CoinPack, owner: String, store: GigiStore) async throws {
        #if DEBUG && targetEnvironment(simulator)
        if isLocalSession {
            guard case .verified(let app) = try await AppTransaction.shared,
                  app.bundleID == Bundle.main.bundleIdentifier, app.environment == .xcode else {
                throw ServiceProblem("Open Gigi with its local StoreKit configuration to use the test wallet.")
            }
            return
        }
        #endif
        let receipt = try await store.preparePurchase(pack, owner: owner)
        let receiptFile = Bundle.main.appStoreReceiptURL?.lastPathComponent
        if receiptFile == "sandboxReceipt", receipt.environment != "Sandbox" {
            throw ServiceProblem("Use a Gigi sandbox account for this App Store purchase.")
        }
        if receiptFile == "receipt", receipt.environment == "Sandbox" {
            throw ServiceProblem("Use your regular Gigi account for this App Store purchase.")
        }
    }

    private func updatePending() {
        guard let account else { pending = false; deferred = false; return }
        let current = queue.transactions.filter { $0.payment.applicationUsername?.lowercased() == paymentToken(for: account) }
        if current.contains(where: { $0.payment.productIdentifier == submittedProduct }) { submittedProduct = nil }
        pending = submittedProduct != nil || !current.isEmpty
        deferred = current.contains { $0.transactionState == .deferred }
    }

    func retryTransactions(manual: Bool = false) {
        if manual { reportedIssues.removeAll() }
        process(queue.transactions)
        #if DEBUG && targetEnvironment(simulator)
        if isLocalSession, let account { recoverLocalPurchases(for: account) }
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    private func recoverLocalPurchases(for owner: String) {
        guard recoveringLocalAccounts.insert(owner).inserted else { return }
        Task {
            defer { recoveringLocalAccounts.remove(owner) }
            for await result in StoreKit.Transaction.unfinished {
                guard isLocalSession, account == owner, let store, store.userID == owner else { return }
                guard case .verified(let signed) = result, signed.environment == .xcode,
                      let pack = CoinPack.slots.first(where: { $0.productID == signed.productID }) else { continue }
                guard SimulatorCoinWallet.matches(signed, owner: owner, pack: pack) else {
                    let hasToken = signed.appAccountToken != nil
                    logger.debug("Skipped an Xcode order with unmatched claims. Member token present: \(hasToken).")
                    continue
                }
                let id = String(signed.id)
                do {
                    let added = try SimulatorCoinWallet.recover(signed, owner: owner, pack: pack)
                    loadSimulatorCredits()
                    if let original = queue.transactions.first(where: {
                        $0.transactionState == .purchased && $0.transactionIdentifier == id &&
                            $0.payment.productIdentifier == pack.productID
                    }) { finish(original) }
                    reportedIssues.remove(id)
                    if added { store.notice("Coins added", "\(pack.quantity.formatted()) Coins were added to your wallet.") }
                } catch {
                    if reportedIssues.insert(id).inserted { store.fail("Your purchase is awaiting confirmation. Open Wallet to retry.") }
                }
            }
        }
    }
    #endif

    private func process(_ transactions: [SKPaymentTransaction]) {
        updatePending()
        guard let store else { return }
        for transaction in transactions {
            let key = ObjectIdentifier(transaction)
            guard !finishing.contains(key) else { continue }
            let token = transaction.payment.applicationUsername?.lowercased()
            let owner = account.flatMap { token == paymentToken(for: $0) ? $0 : nil }
            switch transaction.transactionState {
            case .failed:
                finish(transaction)
                if let owner, owner == account, owner == store.userID {
                    if (transaction.error as? SKError)?.code == .paymentCancelled {
                        store.notice("Purchase canceled", "Your balance is unchanged.")
                    } else {
                        store.fail("The purchase could not be completed. Please try again.")
                    }
                }
            case .restored:
                finish(transaction)
            case .purchased:
                #if DEBUG && targetEnvironment(simulator)
                if isLocalSession, let account, owner == nil {
                    recoverLocalPurchases(for: account)
                    continue
                }
                #endif
                guard let owner, owner == account, owner == store.userID,
                      let id = transaction.transactionIdentifier else { continue }
                guard let pack = CoinPack.slots.first(where: { $0.productID == transaction.payment.productIdentifier }),
                      transaction.payment.quantity == 1 else {
                    if reportedIssues.insert(id).inserted { store.fail("This purchase needs review. Keep your App Store transaction details.") }
                    continue
                }
                guard verifying.insert(id).inserted else { continue }
                Task {
                    defer { verifying.remove(id) }
                    do {
                        guard account == owner, store.userID == owner else { return }
                        let added = try await deliver(pack, owner: owner, id: id, store: store)
                        finish(transaction)
                        reportedIssues.remove(id)
                        if added, owner == store.userID {
                            store.notice("Coins added", "\(pack.quantity.formatted()) Coins were added to your wallet.")
                        }
                    } catch {
                        #if DEBUG && targetEnvironment(simulator)
                        if isLocalSession, owner == account {
                            recoverLocalPurchases(for: owner)
                            return
                        }
                        #endif
                        if owner == store.userID, !(error is CancellationError), reportedIssues.insert(id).inserted {
                            store.fail("Your purchase is awaiting confirmation. Open Wallet and tap Check Pending Purchases to retry.")
                        }
                    }
                }
            case .purchasing, .deferred: break
            @unknown default: break
            }
        }
    }

    private func deliver(_ pack: CoinPack, owner: String, id: String, store: GigiStore) async throws -> Bool {
        #if DEBUG && targetEnvironment(simulator)
        if isLocalSession {
            let added = try SimulatorCoinWallet.credit(pack, owner: owner, transaction: id)
            if account == owner { loadSimulatorCredits() }
            return added
        }
        #endif
        return try await store.deliverPurchase(pack, owner: owner, transaction: id)
    }

    private func finish(_ transaction: SKPaymentTransaction) {
        guard finishing.insert(ObjectIdentifier(transaction)).inserted else { return }
        queue.finishTransaction(transaction)
    }
}

extension GigiPurchases: SKPaymentTransactionObserver, SKProductsRequestDelegate {
    nonisolated func paymentQueue(_ queue: SKPaymentQueue, updatedTransactions transactions: [SKPaymentTransaction]) {
        Task { @MainActor in
            self.process(transactions)
        }
    }

    nonisolated func paymentQueue(_ queue: SKPaymentQueue, removedTransactions transactions: [SKPaymentTransaction]) {
        Task { @MainActor in
            for transaction in transactions { self.finishing.remove(ObjectIdentifier(transaction)) }
            self.updatePending()
        }
    }

    nonisolated func productsRequest(_ request: SKProductsRequest, didReceive response: SKProductsResponse) {
        Task { @MainActor in
            guard self.catalogRequest === request else { return }
            let eligible = self.identifiers.subtracting(response.invalidProductIdentifiers)
            let returned = response.products.filter { eligible.contains($0.productIdentifier) && $0.gigiPrice != nil }
            self.products = Dictionary(returned.map { ($0.productIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
            self.logger.info("StoreKit returned \(self.products.count) eligible packs. Invalid identifiers: \(response.invalidProductIdentifiers.count).")
            if self.products.isEmpty { self.endCatalog(.unavailable) }
            else { self.endCatalog(self.products.count == self.identifiers.count ? .ready : .partial) }
        }
    }

    nonisolated func request(_ request: SKRequest, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.catalogRequest === request else { return }
            self.products = [:]
            self.endCatalog(.failed)
        }
    }
}
