import Foundation
import Security
import UniformTypeIdentifiers

struct ServiceProblem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

struct AccountSession: Codable {
    struct Identity: Codable { let id: String }
    let access_token: String
    let refresh_token: String
    let expires_in: Double
    let user: Identity
}

private struct SavedSession: Codable {
    var session: AccountSession
    var expiry: Date
}

private enum CredentialVault {
    static let key: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "Gigi.Account",
        kSecAttrAccount as String: "active-session"
    ]
    static func get() throws -> Data? {
        var query = key
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(query as CFDictionary, &result)
        if code == errSecItemNotFound { return nil }
        guard code == errSecSuccess, let bytes = result as? Data else {
            throw ServiceProblem("Unlock your iPhone and try again.")
        }
        return bytes
    }
    static func put(_ bytes: Data) throws {
        let attributes: [String: Any] = [kSecValueData as String: bytes]
        let code = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        if code == errSecSuccess { return }
        if code == errSecItemNotFound {
            var item = key.merging(attributes) { _, value in value }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            if SecItemAdd(item as CFDictionary, nil) == errSecSuccess { return }
        }
        throw ServiceProblem("Your session could not be saved. Please sign in again.")
    }
    static func clear() throws {
        let code = SecItemDelete(key as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else {
            throw ServiceProblem("Your session could not be removed. Please try again.")
        }
    }
}

actor GigiBackend {
    private let origin: URL?
    private let publicKey: String
    private let network: URLSession
    private var saved: SavedSession?
    private var pendingRefresh: (id: UUID, task: Task<AccountSession, Error>)?
    private var epoch = UUID()

    init() {
        let config = Bundle.main.url(forResource: "Backend", withExtension: "plist")
            .flatMap { NSDictionary(contentsOf: $0) }
        origin = (config?["ProjectURL"] as? String).flatMap(URL.init(string:))
        publicKey = config?["PublishableKey"] as? String ?? ""
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 30
        settings.timeoutIntervalForResource = 180
        network = URLSession(configuration: settings)
    }

    func restore() throws -> String? {
        guard let bytes = try CredentialVault.get() else { return nil }
        saved = try JSONDecoder().decode(SavedSession.self, from: bytes)
        return saved?.session.user.id.lowercased()
    }

    func register(email: String, password: String, revision: String) async throws {
        let payload: [String: Any] = ["email": email, "password": password,
                                      "data": ["agreement_revision": revision, "consent": true]]
        _ = try await request("functions/v1/register-account", body: payload)
    }

    func login(email: String, password: String, acceptedRevision: String) async throws -> String {
        let bytes = try await request("auth/v1/token", query: [.init(name: "grant_type", value: "password")],
                                      body: ["email": email, "password": password])
        let session = try JSONDecoder().decode(AccountSession.self, from: bytes)
        do {
            _ = try await request("rest/v1/rpc/gigi_accept_agreement",
                                  body: ["accepted_revision": acceptedRevision], token: session.access_token)
            try save(session)
        } catch {
            _ = try? await request("auth/v1/logout", query: [.init(name: "scope", value: "local")],
                                   body: [:], token: session.access_token)
            throw error
        }
        return session.user.id.lowercased()
    }

    private func save(_ session: AccountSession) throws {
        let updated = SavedSession(session: session, expiry: Date().addingTimeInterval(session.expires_in))
        try CredentialVault.put(JSONEncoder().encode(updated))
        saved = updated
    }

    func clear() throws {
        try CredentialVault.clear()
        epoch = UUID()
        pendingRefresh?.task.cancel()
        pendingRefresh = nil
        saved = nil
    }

    func logout() async throws {
        let previous = saved?.session.access_token
        try clear()
        if let previous {
            Task { _ = try? await self.request("auth/v1/logout", query: [.init(name: "scope", value: "local")], body: [:], token: previous) }
        }
    }

    func token() async throws -> String {
        guard let current = saved else { throw ServiceProblem("Sign in to continue.") }
        if current.expiry.timeIntervalSinceNow > 75 { return current.session.access_token }
        let refresh: (id: UUID, task: Task<AccountSession, Error>)
        let generation = epoch
        if let pendingRefresh {
            refresh = pendingRefresh
        } else {
            refresh = (UUID(), Task {
                let bytes = try await self.request("auth/v1/token", query: [.init(name: "grant_type", value: "refresh_token")],
                                                   body: ["refresh_token": current.session.refresh_token])
                return try JSONDecoder().decode(AccountSession.self, from: bytes)
            })
            pendingRefresh = refresh
        }
        defer { if pendingRefresh?.id == refresh.id { pendingRefresh = nil } }
        let result = try await refresh.task.value
        guard generation == epoch, result.user.id.lowercased() == saved?.session.user.id.lowercased() else { throw CancellationError() }
        if pendingRefresh?.id == refresh.id { try save(result) }
        return result.access_token
    }

    func snapshot() async throws -> CommunitySnapshot {
        let bytes = try await request("rest/v1/rpc/gigi_snapshot", body: [:], token: try await token())
        return try JSONDecoder().decode(CommunitySnapshot.self, from: bytes)
    }
    func coinOrder(owner: String, pack: CoinPack, transactionID: String?) async throws -> CoinOrderReceipt {
        let bearer = try await token()
        guard saved?.session.user.id.lowercased() == owner else { throw CancellationError() }
        var fields = ["action": transactionID == nil ? "prepare" : "deliver", "productID": pack.productID]
        fields["transactionID"] = transactionID
        let bytes = try await request("functions/v1/coin-purchase", body: fields, token: bearer)
        let receipt = try JSONDecoder().decode(CoinOrderReceipt.self, from: bytes)
        guard receipt.member == owner, receipt.productID == pack.productID, receipt.coins == pack.quantity,
              receipt.transactionID == transactionID, (receipt.newCredit != nil) == (transactionID != nil),
              ["Production", "Sandbox"].contains(receipt.environment) else {
            throw ServiceProblem("Your coin order could not be confirmed.")
        }
        return receipt
    }

    func walletActivity() async throws -> [WalletEntry] {
        let bytes = try await request("rest/v1/rpc/gigi_wallet_activity", body: [:], token: try await token())
        return try JSONDecoder().decode([WalletEntry].self, from: bytes)
    }
    func action(_ name: String, fields: [String: String]) async throws -> CommunitySnapshot {
        let bearer = try await token()
        let bytes = try await request("rest/v1/rpc/gigi_action", body: ["operation": name, "fields": fields], token: bearer)
        return try JSONDecoder().decode(CommunitySnapshot.self, from: bytes)
    }
    func deleteAccount() async throws {
        _ = try await request("functions/v1/delete-account", body: ["confirm": true], token: try await token())
        try clear()
    }

    func upload(_ url: URL, kind: String) async throws -> String {
        guard let owner = saved?.session.user.id.lowercased() else { throw ServiceProblem("Sign in to upload media.") }
        let ext = url.pathExtension.lowercased()
        guard let type = UTType(filenameExtension: ext), let mime = type.preferredMIMEType,
              type.conforms(to: .movie) || type.conforms(to: .image) || type.conforms(to: .audio) else {
            throw ServiceProblem("Choose a supported image, video, or audio file.")
        }
        let path = owner + "/" + UUID().uuidString.lowercased() + "." + ext
        var req = try makeRequest("storage/v1/object/gigi-media/" + path, token: try await token())
        req.setValue(mime, forHTTPHeaderField: "Content-Type")
        let (bytes, response) = try await network.upload(for: req, fromFile: url)
        try validate(bytes, response)
        return "storage:" + path
    }
    func mediaURL(_ ref: String) async throws -> URL {
        if ref.hasPrefix("storage:") {
            let object = String(ref.dropFirst(8))
            guard !object.contains(".."), !object.contains("?"), !object.hasPrefix("/") else {
                throw ServiceProblem("This media is unavailable.")
            }
            let bytes = try await request("storage/v1/object/sign/gigi-media/" + object, body: ["expiresIn": 180], token: try await token())
            struct Signature: Decodable { let signedURL: String }
            let signed = try JSONDecoder().decode(Signature.self, from: bytes).signedURL
            guard let origin, signed.hasPrefix("/object/sign/"),
                  let url = URL(string: "storage/v1" + signed, relativeTo: origin.appendingPathComponent("/"))?.absoluteURL else {
                throw ServiceProblem("This media is unavailable.")
            }
            return url
        }
        if let url = URL(string: ref), url.scheme == "https" { return url }
        if let url = URL(string: ref), url.isFileURL,
           url.standardizedFileURL.path.hasPrefix(NSHomeDirectory() + "/") { return url }
        let resource = ref.hasPrefix("bundle:") ? String(ref.dropFirst(7)) : ref
        guard !resource.contains("/"), let url = Bundle.main.url(forResource: resource, withExtension: nil) else {
            throw ServiceProblem("This media is unavailable.")
        }
        return url
    }

    private func makeRequest(_ path: String, query: [URLQueryItem] = [], token: String?) throws -> URLRequest {
        guard let origin, origin.scheme == "https", !publicKey.isEmpty,
              var components = URLComponents(url: origin.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw ServiceProblem("Gigi could not connect to its service.")
        }
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw ServiceProblem("Gigi could not connect to its service.") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(publicKey, forHTTPHeaderField: "apikey")
        if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        return req
    }
    private func request(_ path: String, query: [URLQueryItem] = [], body: [String: Any], token: String? = nil) async throws -> Data {
        var req = try makeRequest(path, query: query, token: token)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (bytes, response) = try await network.data(for: req)
        try validate(bytes, response)
        return bytes
    }
    private func validate(_ bytes: Data, _ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw ServiceProblem("Check your connection and try again.") }
        guard !(200..<300).contains(http.statusCode) else { return }
        let json = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any]
        let code = (json?["error_code"] as? String ?? "").lowercased()
        let detail = (json?["message"] as? String ?? "").lowercased()
        let message: String
        switch code {
        case "invalid_credentials", "email_not_confirmed": message = "Check your email and password, then try again."
        case "user_already_exists", "email_exists": message = "An account already uses this email. Try signing in."
        case "weak_password": message = "Choose a stronger password and try again."
        case "over_request_rate_limit", "over_email_send_rate_limit": message = "Please wait a moment before trying again."
        case "refresh_token_not_found", "refresh_token_already_used", "session_not_found": throw SessionExpired()
        default:
            if detail == "sign in to continue." && (json?["code"] as? String) == "42501" { throw SessionExpired() }
            if detail == "unable to create this account. check your details or try signing in." { message = "This account could not be created. Check your details or try signing in." }
            else if detail == "please review the current gigi agreements." { message = "Update Gigi to review the current agreements, then sign in again." }
            else if detail == "coin purchases are temporarily unavailable." || detail == "wallet unavailable." {
                message = "Coin purchases are temporarily unavailable. Please try again later."
            }
            else if detail.contains("insufficient") || detail.contains("enough coins") { message = "You need more coins for this action." }
            else if detail.contains("already claimed") { message = "Today's coins have already been claimed." }
            else if detail.contains("challenge") && detail.contains("closed") { message = "This challenge has ended. You can still post a regular clip." }
            else if detail.contains("blocked") { message = "This interaction is unavailable." }
            else if http.statusCode == 401 { message = "Your session could not be verified. Sign in again." }
            else if http.statusCode == 413 { message = "This file is too large. Choose a smaller file." }
            else if http.statusCode == 429 { message = "Please wait a moment and try again." }
            else { message = "Gigi could not complete this request. Please try again." }
        }
        throw ServiceProblem(message)
    }
}
struct SessionExpired: LocalizedError {
    var errorDescription: String? { "Your session has expired. Sign in again." }
}

extension GigiBackend {
    func observeMessages(member: String, onChange: @Sendable () async -> Void) async throws {
        let bearer = try await token()
        guard let owner = UUID(uuidString: member) else { throw SessionExpired() }
        guard let origin,
              var parts = URLComponents(url: origin.appendingPathComponent("realtime/v1/websocket"), resolvingAgainstBaseURL: false) else {
            throw ServiceProblem("Messaging is temporarily unavailable.")
        }
        parts.scheme = "wss"
        parts.queryItems = [.init(name: "apikey", value: publicKey), .init(name: "vsn", value: "1.0.0")]
        guard let url = parts.url else { throw ServiceProblem("Messaging is temporarily unavailable.") }
        let socket = network.webSocketTask(with: url)
        socket.resume()
        let topic = "realtime:gigi-inbox"
        func send(_ topic: String, _ event: String, _ payload: [String: Any], _ ref: String) async throws {
            let body: [String: Any] = ["topic":topic,"event":event,"payload":payload,"ref":ref]
            let bytes = try JSONSerialization.data(withJSONObject: body)
            try await socket.send(.string(String(decoding: bytes, as: UTF8.self)))
        }
        try await withTaskCancellationHandler(operation: {
            defer { socket.cancel(with: .goingAway, reason: nil) }
            let change: [String: String] = ["event":"*","schema":"public","table":"gigi_messages"]
            let preferences = ["event": "*", "schema": "public", "table": "gigi_inbox_revisions",
                               "filter": "member=eq." + owner.uuidString.lowercased()]
            let config: [String: Any] = ["broadcast":["ack":false,"self":false],"presence":["key":""],"postgres_changes":[change, preferences]]
            try await send(topic, "phx_join", ["config":config,"access_token":bearer], "1")
            let heartbeat = Task {
                do {
                    var last = bearer
                    while !Task.isCancelled {
                        try await Task.sleep(for: .seconds(24))
                        let current = try await self.token()
                        if current != last {
                            try await send(topic, "access_token", ["access_token":current], UUID().uuidString)
                            last = current
                        }
                        try await send("phoenix", "heartbeat", [:], UUID().uuidString)
                    }
                } catch { socket.cancel(with: .goingAway, reason: nil) }
            }
            defer { heartbeat.cancel() }
            while !Task.isCancelled {
                let event = try await socket.receive()
                let bytes: Data
                switch event {
                case .data(let data): bytes = data
                case .string(let text): bytes = Data(text.utf8)
                @unknown default: continue
                }
                let envelope = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any]
                let kind = envelope?["event"] as? String
                if kind == "postgres_changes" { await onChange() }
                let payload = envelope?["payload"] as? [String: Any]
                if kind == "phx_reply", envelope?["ref"] as? String == "1", payload?["status"] as? String == "ok" {
                    await onChange()
                }
                if kind == "phx_close" || kind == "phx_error" || payload?["status"] as? String == "error" {
                    throw ServiceProblem("Messaging was interrupted. Gigi will reconnect.")
                }
            }
        }, onCancel: { socket.cancel(with: .goingAway, reason: nil) })
    }
}
