import SwiftUI
import UIKit

enum Route: Hashable {
    case work(String, fromPlayer: Bool = false), player(String), creator(String), chat(String), composer(String?), challenge(String)
    case wallet, gifts(String), terms, privacy, community(CommunityRoute)

    fileprivate var isPlayerOrWorkDetail: Bool {
        switch self {
        case .player, .work: return true
        default: return false
        }
    }
}

@MainActor
final class GigiStore: ObservableObject {
    @Published private(set) var data = CommunitySnapshot()
    @Published private(set) var loadedSnapshot = false
    @Published private(set) var initialLoadFailed = false
    @Published private(set) var userID: String?
    @Published var selectedTab = 0
    @Published var paths = Array(repeating: [Route](), count: 4)
    @Published private(set) var restored = false
    private var safetyOrders = Array(repeating: SafetyListOrder(), count: 4)
    private var safetyReceipts: [Int: [SafetyReceipt]] = [:]

    func ordered<T>(_ rows: [T], list: String, tab: Int? = nil, id: KeyPath<T, String>) -> [T] {
        safetyOrders[tab ?? selectedTab].rows(rows, key: list, id: id)
    }

    func moderate(_ action: SafetyAction, onCommentReported: (() -> Void)? = nil) async throws {
        let tab = selectedTab
        let origin = paths[tab]
        let session = sessionID
        let key = action.operation + "/" + (action.fields["id"] ?? "")
        guard activeActions.insert(key).inserted else { return }
        defer { if sessionID == session { activeActions.remove(key) } }
        if case .report(_, "comment", _) = action {
            try await mutate(action.operation, action.fields)
            guard sessionID == session else { throw CancellationError() }
            safetyOrders[tab].refresh()
            if selectedTab == tab && paths[tab] == origin { onCommentReported?() }
            return
        }
        let reportingVideo: Bool
        if case let .report(id, "work", _) = action {
            reportingVideo = data.works.first { $0.id == id }?.kind == "video"
        } else {
            reportingVideo = false
        }
        let form = modals.presentedForm
        try await synchronize({
            let snapshot = try await self.backend.action(action.operation, fields: action.fields)
            guard self.sessionID == session else { throw CancellationError() }
            if self.selectedTab == tab && self.paths[tab] == origin {
                await self.modals.closeSafetyForm(form)
            }
            return snapshot
        }) { snapshot in
            self.safetyOrders[tab].refresh()
            var path = self.paths[tab]
            if path == origin {
                switch action {
                case .block: path.removeAll()
                case .report where reportingVideo:
                    // The player and its details can be stacked even when the player opened on a different clip.
                    while path.last?.isPlayerOrWorkDetail == true { path.removeLast() }
                case .report: if !path.isEmpty { path.removeLast() }
                }
            }
            while let route = path.last {
                let visible: Bool
                switch route {
                case let .chat(id): visible = snapshot.dancer(id)?.canMessage == true
                case let .creator(id): visible = snapshot.dancer(id) != nil
                case let .work(id, _), let .player(id): visible = snapshot.works.contains { $0.id == id }
                default: visible = true
                }
                if visible { break }
                path.removeLast()
            }
            self.safetyReceipts[tab, default: []].append(action.receipt)
            self.paths[tab] = path
        }
    }

    func showSafetyReceipt(tab: Int, route: Route?) {
        guard selectedTab == tab, paths[tab].last == route,
              let receipts = safetyReceipts.removeValue(forKey: tab) else { return }
        for receipt in receipts { modals.show(receipt) }
    }

    private let backend = GigiBackend()
    private let modals = ModalCenter()
    private var listener: Task<Void, Never>?
    private var tail: Task<Void, Never>?
    private var sessionID = UUID()
    private var activeActions = Set<String>()
    private var started = false
    private var backgroundIssue: String?

    func restore() async {
        guard !started else { return }
        started = true
        do { userID = try await backend.restore() }
        catch { present(error) }
        CheckInReminder.shared.setAccount(userID)
        restored = true
    }

    func authenticate(email: String, password: String, registration: Bool) async throws {
        if registration {
            try await backend.register(email: email, password: password, revision: Agreements.revision)
        } else {
            let id = try await backend.login(email: email, password: password, acceptedRevision: Agreements.revision)
            reset(to: id)
            await refresh()
        }
    }
    func open(_ route: Route) {
        if case .chat(let peer) = route, peer == userID || data.dancer(peer)?.canMessage != true {
            fail("Messaging is unavailable for this dancer.")
            return
        }
        paths[selectedTab].append(route)
    }

    func verifyChatPreview(peer: String, owner: String) async throws {
        let generation = sessionID
        guard userID == owner else { throw CancellationError() }
        try await synchronize { try await self.backend.snapshot() }
        try Task.checkCancellation()
        guard generation == sessionID else { throw CancellationError() }
        guard peer != owner, data.dancer(peer)?.canMessage == true else {
            throw ServiceProblem("This conversation is unavailable.")
        }
    }

    @discardableResult func requireAccount() -> Bool {
        if userID != nil { return true }
        fail("Sign in to continue.")
        return false
    }

    func fail(_ message: String) { modals.show("Something went wrong", message) }
    func notice(_ title: String, _ message: String, onOK: @escaping () -> Void = {}) {
        modals.show(title, message, onOK: onOK)
    }
    func present(_ error: Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
        if error is SessionExpired {
            Task {
                do { try await backend.clear(); reset(to: nil) }
                catch { fail("Unlock your iPhone and sign in again.") }
            }
        }
        fail(Self.message(for: error))
    }
    static func message(for error: Error) -> String {
        if error is ServiceProblem || error is SessionExpired || error is CommunityMediaError || error is DanceMediaError { return error.localizedDescription }
        if let network = error as? URLError {
            return network.code == .notConnectedToInternet ? "You are offline. Check your connection and try again." : "The connection was interrupted. Please try again."
        }
        return "This action could not be completed. Please try again."
    }

    func logout() {
        Task {
            do { try await backend.logout(); reset(to: nil) }
            catch { present(error) }
        }
    }
    func deleteAccount() {
        guard let account = userID else { return }
        Task {
            do {
                try await backend.deleteAccount()
                reset(to: nil)
                let draftCleanup = Result { try MediaDraftLibrary.removeAll(for: account) }
                let chatCleanup = Result { try ChatArchive.removeAll(for: account) }
                switch (draftCleanup, chatCleanup) {
                case (.success, .success): notice("Account deleted", "Your account has been removed.")
                default: notice("Account deleted", "Your account has been removed. Some local drafts could not be erased from this iPhone.")
                }
            } catch { present(error) }
        }
    }
    private func reset(to id: String?) {
        CheckInReminder.shared.setAccount(id)
        listener?.cancel()
        listener = nil
        tail?.cancel()
        tail = nil
        sessionID = UUID()
        activeActions.removeAll()
        safetyOrders = Array(repeating: SafetyListOrder(), count: 4)
        safetyReceipts.removeAll()
        backgroundIssue = nil
        paths = Array(repeating: [], count: 4)
        selectedTab = 0
        loadedSnapshot = false
        initialLoadFailed = false
        data = CommunitySnapshot()
        userID = id
    }

    // Serialize snapshot reads and writes so a slower, older response cannot undo a later change.
    private func synchronize(_ operation: @escaping () async throws -> CommunitySnapshot, accepted: ((CommunitySnapshot) -> Void)? = nil) async throws {
        let previous = tail
        let generation = sessionID
        let task = Task { @MainActor in
            await previous?.value
            guard generation == sessionID, userID != nil else { throw CancellationError() }
            let result = try await operation()
            guard generation == sessionID else { throw CancellationError() }
            accepted?(result)
            data = result
            loadedSnapshot = true
            initialLoadFailed = false
            backgroundIssue = nil
        }
        tail = Task { _ = try? await task.value }
        try await task.value
    }
    @discardableResult func refresh(reorderLists: Bool = false) async -> Bool {
        guard userID != nil else { return false }
        let tab = selectedTab
        do {
            try await synchronize({ try await self.backend.snapshot() }) { _ in
                if reorderLists { self.safetyOrders[tab].refresh() }
            }
            return true
        } catch {
            if !loadedSnapshot { initialLoadFailed = true }
            present(error)
            return false
        }
    }
    private func refreshInBackground() async {
        guard userID != nil else { return }
        do { try await synchronize { try await self.backend.snapshot() } }
        catch {
            if !loadedSnapshot { initialLoadFailed = true }
            let message = Self.message(for: error)
            if backgroundIssue != message { backgroundIssue = message; present(error) }
        }
    }
    func setActive(_ active: Bool) {
        listener?.cancel()
        listener = nil
        guard active, let member = userID else { return }
        let generation = sessionID
        listener = Task {
            var delay = 2
            while !Task.isCancelled, generation == sessionID {
                await refreshInBackground()
                do {
                    try await backend.observeMessages(member: member) { [weak self] in
                        guard let self, await self.sessionID == generation else { return }
                        await self.refreshInBackground()
                    }
                } catch {
                    if Task.isCancelled { return }
                    if error is SessionExpired { present(error); return }
                }
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                delay = min(delay * 2, 30)
            }
        }
    }
    func mutate(_ action: String, _ fields: [String: String]) async throws {
        guard userID != nil else { throw ServiceProblem("Sign in to continue.") }
        try await synchronize { try await self.backend.action(action, fields: fields) }
    }
    func preparePurchase(_ pack: CoinPack, owner: String) async throws -> CoinOrderReceipt {
        let generation = sessionID
        guard userID == owner else { throw CancellationError() }
        let receipt = try await backend.coinOrder(owner: owner, pack: pack, transactionID: nil)
        guard generation == sessionID else { throw CancellationError() }
        return receipt
    }

    func deliverPurchase(_ pack: CoinPack, owner: String, transaction: String) async throws -> Bool {
        guard userID == owner else { throw CancellationError() }
        var newCredit = false
        try await synchronize {
            let receipt = try await self.backend.coinOrder(owner: owner, pack: pack, transactionID: transaction)
            newCredit = receipt.newCredit == true
            return try await self.backend.snapshot()
        }
        return newCredit
    }

    func walletActivity() async throws -> [WalletEntry] {
        #if DEBUG && targetEnvironment(simulator)
        if GigiPurchases.shared.isLocalSession, let userID {
            return Array(try SimulatorCoinWallet.entries(for: userID).prefix(50))
        }
        #endif
        let generation = sessionID
        let entries = try await backend.walletActivity()
        guard generation == sessionID else { throw CancellationError() }
        return entries
    }
    func perform(_ action: String, _ fields: [String:String], completion: (() -> Void)? = nil) {
        guard requireAccount() else { return }
        let key = action + "|" + (fields["id"] ?? "")
        guard activeActions.insert(key).inserted else { return }
        let generation = sessionID
        Task {
            defer { if generation == sessionID { activeActions.remove(key) } }
            do { try await mutate(action, fields); completion?() }
            catch { present(error) }
        }
    }
    func upload(_ file: URL, kind: String) async throws -> String { try await backend.upload(file, kind: kind) }
    func mediaURL(_ reference: String) async throws -> URL { try await backend.mediaURL(reference) }
}

@MainActor
private final class ModalCenter {
    private enum Notice {
        case alert(title: String, body: String, onOK: () -> Void)
        case receipt(SafetyReceipt)

        func hasMessage(_ message: String) -> Bool {
            if case let .alert(_, body, _) = self { return body == message }
            return false
        }
    }
    private var pending: [Notice] = []
    private var current: Notice?

    private var root: UIViewController? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }?.rootViewController
    }

    var presentedForm: UIViewController? { root?.presentedViewController }

    // Finish sheet dismissal before publishing a snapshot that can remove its SwiftUI host.
    func closeSafetyForm(_ form: UIViewController?) async {
        guard let form, let presenter = form.presentingViewController,
              presenter.presentedViewController === form else { return }
        if form.isBeingDismissed, let transition = form.transitionCoordinator {
            await withCheckedContinuation { continuation in
                if !transition.animate(alongsideTransition: nil, completion: { _ in continuation.resume() }) {
                    continuation.resume()
                }
            }
        } else {
            await withCheckedContinuation { continuation in
                presenter.dismiss(animated: true) { continuation.resume() }
            }
        }
    }

    func show(_ title: String, _ body: String, onOK: @escaping () -> Void = {}) {
        if current?.hasMessage(body) == true || pending.contains(where: { $0.hasMessage(body) }) { return }
        pending.append(.alert(title: title, body: body, onOK: onOK))
        displayNext()
    }

    func show(_ receipt: SafetyReceipt) {
        pending.append(.receipt(receipt))
        displayNext()
    }

    private func displayNext() {
        guard current == nil, let next = pending.first else { return }
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?.windows.first(where: { $0.isKeyWindow }),
              var presenter = window.rootViewController else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.displayNext() }
            return
        }
        if case .receipt = next, presenter.presentedViewController != nil || presenter.transitionCoordinator != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.displayNext() }
            return
        }
        while let visible = presenter.presentedViewController { presenter = visible }
        guard !(presenter is UIAlertController), !presenter.isBeingDismissed, presenter.viewIfLoaded?.window != nil else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.displayNext() }
            return
        }
        current = pending.removeFirst()
        switch next {
        case .receipt(let receipt):
            let dialog = UIHostingController(rootView: SafetyReceiptDialog(receipt: receipt) { [weak self, weak presenter] in
                guard let dialog = presenter?.presentedViewController, !dialog.isBeingDismissed else { return }
                dialog.dismiss(animated: true) {
                    self?.current = nil
                    self?.displayNext()
                }
            })
            dialog.modalPresentationStyle = .overFullScreen
            dialog.modalTransitionStyle = .crossDissolve
            dialog.view.backgroundColor = .clear
            dialog.view.accessibilityViewIsModal = true
            presenter.present(dialog, animated: true)
        case let .alert(title, body, onOK):
            let dialog = UIAlertController(title: title, message: body, preferredStyle: .alert)
            dialog.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
                onOK()
                self?.current = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.displayNext() }
            })
            presenter.present(dialog, animated: true)
        }
    }
}
