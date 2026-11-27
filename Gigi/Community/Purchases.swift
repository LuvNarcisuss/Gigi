import Foundation
import StoreKit
import SwiftUI

struct CoinPack: Decodable, Identifiable {
    let id: Int
    let productID: String?
    let quantity: Int?
    let amount: Decimal?

    static let slots: [CoinPack] = {
        guard let url = Bundle.main.url(forResource: "CoinPacks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let packs = try? JSONDecoder().decode([CoinPack].self, from: data),
              packs.count == 9, Set(packs.map(\.id)).count == 9 else {
            return (1...9).map { CoinPack(id: $0, productID: nil, quantity: nil, amount: nil) }
        }
        return packs.sorted { $0.id < $1.id }
    }()
}

@MainActor
final class GigiPurchases: NSObject, ObservableObject {
    static let shared = GigiPurchases()

    @Published private(set) var products: [String: SKProduct] = [:]
    @Published private(set) var busyProducts = Set<String>()
    @Published private(set) var loading = false
    private weak var store: GigiStore?
    private var observing = false
    private var catalogRequest: SKProductsRequest?
    private var receiptRequest: SKReceiptRefreshRequest?
    private var verifying = Set<String>()

    private var identifiers: Set<String> {
        Set(CoinPack.slots.filter { ($0.quantity ?? 0) > 0 }.compactMap(\.productID).filter { !$0.isEmpty })
    }

    func start(store: GigiStore) {
        self.store = store
        if !observing {
            observing = true
            SKPaymentQueue.default().add(self)
        }
        retryTransactions()
    }

    func loadCatalog(store: GigiStore) {
        start(store: store)
        guard !identifiers.isEmpty, catalogRequest == nil else { return }
        let request = SKProductsRequest(productIdentifiers: identifiers)
        request.delegate = self
        catalogRequest = request
        loading = true
        request.start()
    }

    func buy(_ pack: CoinPack) {
        guard let store, store.requireAccount() else { return }
        guard SKPaymentQueue.canMakePayments() else {
            store.fail("Purchases are restricted on this device.")
            return
        }
        guard let owner = store.userID.flatMap(UUID.init(uuidString:)),
              let identifier = pack.productID, !busyProducts.contains(identifier),
              let product = products[identifier] else {
            store.fail("This coin pack is currently unavailable.")
            return
        }
        let payment = SKMutablePayment(product: product)
        payment.applicationUsername = owner.uuidString.lowercased()
        busyProducts.insert(identifier)
        SKPaymentQueue.default().add(payment)
    }

    func retryTransactions(refreshReceipt: Bool = false) {
        let queue = SKPaymentQueue.default()
        guard let account = store?.userID?.lowercased() else {
            busyProducts = []
            return
        }
        let current = queue.transactions.filter { $0.payment.applicationUsername?.lowercased() == account }
        busyProducts = Set(current.filter { $0.transactionState != .failed }.map { $0.payment.productIdentifier })
        if refreshReceipt, current.contains(where: { $0.transactionState == .purchased }),
           receiptData == nil, receiptRequest == nil {
            let request = SKReceiptRefreshRequest(receiptProperties: nil)
            request.delegate = self
            receiptRequest = request
            request.start()
        }
        process(queue.transactions)
    }

    private var receiptData: Data? {
        guard let url = Bundle.main.appStoreReceiptURL,
              let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return data
    }

    private func process(_ transactions: [SKPaymentTransaction]) {
        guard let store else { return }
        let queue = SKPaymentQueue.default()
        for transaction in transactions {
            let productID = transaction.payment.productIdentifier
            let owner = transaction.payment.applicationUsername?.lowercased()
            let matches = owner != nil && owner == store.userID?.lowercased()
            switch transaction.transactionState {
            case .failed:
                if matches {
                    busyProducts.remove(productID)
                    let error = transaction.error as NSError?
                    if error?.code != SKError.Code.paymentCancelled.rawValue {
                        store.fail("The purchase could not be completed. Please try again.")
                    }
                }
                queue.finishTransaction(transaction)
            case .restored:
                // Coin packs are consumable. StoreKit does not restore consumables.
                queue.finishTransaction(transaction)
            case .purchasing, .deferred:
                if matches { busyProducts.insert(productID) }
            case .purchased:
                guard matches, identifiers.contains(productID),
                      let id = transaction.transactionIdentifier, let receipt = receiptData,
                      verifying.insert(id).inserted else { continue }
                busyProducts.insert(productID)
                Task { @MainActor in
                    defer { verifying.remove(id) }
                    guard owner == store.userID?.lowercased() else { return }
                    do {
                        try await store.mutate("purchase", [
                            "id": id, "productID": productID, "receipt": receipt.base64EncodedString()
                        ])
                        queue.finishTransaction(transaction)
                        if owner == store.userID?.lowercased() { busyProducts.remove(productID) }
                    } catch {
                        if owner == store.userID?.lowercased() {
                            store.fail("Your purchase is awaiting verification. Open Wallet to retry.")
                        }
                    }
                }
            @unknown default:
                break
            }
        }
    }
}

extension GigiPurchases: SKPaymentTransactionObserver, SKProductsRequestDelegate {
    nonisolated func paymentQueue(_ queue: SKPaymentQueue, updatedTransactions transactions: [SKPaymentTransaction]) {
        Task { @MainActor in self.process(transactions) }
    }

    nonisolated func productsRequest(_ request: SKProductsRequest, didReceive response: SKProductsResponse) {
        Task { @MainActor in
            guard self.catalogRequest === request else { return }
            self.products = Dictionary(uniqueKeysWithValues: response.products.map { ($0.productIdentifier, $0) })
            self.catalogRequest = nil
            self.loading = false
        }
    }

    nonisolated func requestDidFinish(_ request: SKRequest) {
        Task { @MainActor in
            guard self.receiptRequest === request else { return }
            self.receiptRequest = nil
            self.retryTransactions()
        }
    }

    nonisolated func request(_ request: SKRequest, didFailWithError error: Error) {
        Task { @MainActor in
            if self.catalogRequest === request {
                self.catalogRequest = nil
                self.loading = false
                self.store?.fail("The App Store could not load coin packs. Pull down to retry.")
            } else if self.receiptRequest === request {
                self.receiptRequest = nil
                self.store?.fail("The App Store could not refresh your receipt. Please try again.")
            }
        }
    }
}
