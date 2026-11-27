import Foundation
import XCTest

final class GigiCommunityJourneyTests: XCTestCase {
    @MainActor
    func testTwoMemberCommunityJourney() async throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let scopeValue = environment["GIGI_QA_COMMUNITY_SCOPE"] ?? environment["TEST_RUNNER_GIGI_QA_COMMUNITY_SCOPE"] ?? "full"
        guard let scope = CommunityQAScope(rawValue: scopeValue) else { throw CommunityQAError("Unknown community journey scope.") }
        let autoFillWasEnabled = try DevicePrompts.setLabAutoFill(false)
        addTeardownBlock { @MainActor in
            if autoFillWasEnabled { try DevicePrompts.setLabAutoFill(true) }
        }
        let member = try CommunityQAAccount(role: "COMMUNITY")
        let peer = try CommunityQAAccount(role: "PEER")
        guard member.email != peer.email else { throw CommunityQAError("Use two different temporary email addresses.") }
        addTeardownBlock { try await peer.cleanup() }
        addTeardownBlock { try await member.cleanup() }

        let me = try await member.create()
        let other = try await peer.create()
        let suffix = String(other.prefix(6))
        let peerName = "Studio Partner " + suffix
        let hello = "Ready for practice " + suffix
        let reply = "See you in the studio " + suffix
        _ = try await peer.action("profile", ["name": peerName, "city": "Lisbon", "bio": "Practicing footwork."])
        _ = try await peer.action("follow", ["id": me, "enabled": "true"])
        _ = try await peer.send(hello, to: me)

        let ui = CommunityUI(app: XCUIApplication()) { name, shot in
            let image = XCTAttachment(screenshot: shot)
            image.name = "Community-" + name
            image.lifetime = .keepAlways
            self.add(image)
        }
        do {
            try ui.signIn(email: member.email, password: member.password, owner: me)
            if scope == .full {
                try ui.editProfile()
                try await member.verify("Edited city") { $0.dancers.contains { $0.id == me && $0.city == "Oslo" } }
                try ui.followAndChat(peer: peerName, peerID: other, hello: hello, reply: reply)
                try await peer.verify("Server-accepted reply and read state") { snapshot in
                    snapshot.messages.contains { $0.senderID == me && $0.recipientID == other && $0.text == reply } &&
                    snapshot.messages.contains { $0.senderID == other && $0.text == hello && $0.read }
                }
                try await member.verify("Reciprocal relationship") { $0.following.contains(other) && $0.followers.contains(other) }
                try ui.relationshipLists(peer: peerName)
                try ui.openInbox(peer: peerName)
                let incoming = "The next set is ready " + suffix
                let incomingID = try await peer.send(incoming, to: me)
                try ui.markNewMessageRead(incoming)
                try await peer.verify("Mark all as read") { $0.messages.contains { $0.id == incomingID && $0.read } }
            }
            if scope == .full || scope == .remaining || scope == .safety {
                try ui.block(peer: peerName, peerID: other)
                try await member.verify("Blocked peer and hidden conversation") {
                    $0.blocked.contains(other) && !$0.following.contains(other) && !$0.followers.contains(other) &&
                    !$0.messages.contains { $0.senderID == other || $0.recipientID == other }
                }
                try ui.unblockAndInspectLanguage(peer: peerName)
                try await member.verify("Unblocked without restoring follow") { !$0.blocked.contains(other) && !$0.following.contains(other) }
            }
            if scope == .full || scope == .remaining || scope == .gifts {
                let before = try await member.snapshot()
                guard let clip = before.works.first(where: { $0.authorID == "41000000-0000-4000-8000-000000000001" && $0.kind == "video" && $0.status == "approved" }),
                      let studio = before.dancers.first(where: { $0.id == clip.authorID }), before.balance < 100 else {
                    throw CommunityQAError("The editorial clip or new member wallet precondition is unavailable.")
                }
                try ui.inspectCreatorAndGifts(clip: clip.id, studio: studio, balance: before.balance)
                try await member.verify("No spend or receipt after cancellation and insufficient balance") {
                    $0.balance == before.balance && $0.giftReceipts.count == before.giftReceipts.count
                }
            }
            if scope != .gifts {
                try ui.reportLast(peer: peerName, peerID: other)
                try await member.verify("Reported peer hidden from the reporter") { !$0.dancers.contains { $0.id == other } }
            }
            try ui.logOut()
        } catch {
            // Do not capture an account form while credentials may be present.
            if !ui.app.secureTextFields.firstMatch.exists { ui.capture("Failure") }
            throw error
        }
    }
}

private enum CommunityQAScope: String { case full, remaining, safety, gifts, report }

@MainActor
private struct CommunityUI {
    let app: XCUIApplication
    let record: (String, XCUIScreenshot) -> Void

    func capture(_ title: String) { record(title, app.screenshot()) }

    func signIn(email: String, password: String, owner: String) throws {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-gigi.onboarding.v1", "YES"]
        app.launch()
        DevicePrompts.finishExpiredSession(in: app)
        let emailField = app.textFields["auth.email"]
        try expect(emailField, "Signed-out account entry", seconds: 20)
        try enter(email, into: emailField)
        try enter(password, into: app.secureTextFields["auth.password"])
        let consent = app.buttons["Accept the Terms of Use and Privacy Policy"]
        if consent.value as? String != "Checked" { try tap(consent) }
        try tap(app.buttons["auth.submit"])
        try expect(app.buttons["Create a post"], "Authenticated Home", seconds: 45)
        DevicePrompts.dismissPasswordSave(in: app)
        try tap(app.buttons["Profile"])
        try expect(app.staticTexts[handle(owner)], "Authenticated temporary member handle")
    }

    func editProfile() throws {
        try tap(app.buttons["Edit"])
        try expect(app.buttons["Change cover photo"], "Cover editor")
        try expect(app.buttons["Change profile photo"], "Avatar editor")
        try expect(app.textFields["Display name"], "Display name editor")
        capture("EditProfile")
        try enter("Oslo", into: app.textFields["City"])
        try tap(app.buttons["Save"])
        try expect(app.buttons["Edit"], "Saved profile", seconds: 25)
    }

    func followAndChat(peer: String, peerID: String, hello: String, reply: String) throws {
        try tap(buttonStarting("Followers"))
        try tap(app.buttons[peer])
        try expect(app.staticTexts[handle(peerID)], "Temporary peer profile")
        capture("MemberProfile")
        try tap(app.buttons["Follow"])
        try expect(app.buttons["Following"], "Server-acknowledged follow", seconds: 20)
        try tap(app.buttons["Message"])
        try expect(app.staticTexts[hello], "Peer's private message", seconds: 20)
        try expect(app.buttons["Record a voice message"], "Voice message control")
        try expect(app.buttons["Send a photo"], "Photo message control")
        let inputs = app.textFields.allElementsBoundByIndex + app.textViews.allElementsBoundByIndex
        guard let field = inputs.first(where: { $0.placeholderValue == "Say hi…" || $0.label == "Say hi…" || ($0.value as? String) == "Say hi…" }) ?? inputs.last else {
            throw CommunityQAError("The chat composer is missing.")
        }
        try enter(reply, into: field)
        try tap(app.buttons["Send message"])
        try expect(app.staticTexts[reply], "Outgoing reply")
        capture("Conversation")
        try back()
        try expect(app.staticTexts[handle(peerID)], "Return from the conversation")
        try tap(app.buttons["Back"])
        try expect(app.navigationBars["Followers"], "Followers list")
        capture("Followers")
        try back()
    }

    func relationshipLists(peer: String) throws {
        try tap(buttonStarting("Following"))
        try expect(app.navigationBars["Following"], "Following list")
        try expect(app.buttons[peer], "The followed peer")
        try expect(app.buttons["Message"], "Member list chat shortcut")
        capture("Following")
        try back()
    }

    func openInbox(peer: String) throws {
        try tap(app.buttons["Messages"])
        try expect(app.buttons["Message " + peer], "Quick contact")
        try expect(app.buttons["View " + peer + " profile"], "Conversation profile link")
        capture("Inbox")
    }

    func markNewMessageRead(_ text: String) throws {
        let combined = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        try wait("Realtime inbox update", seconds: 30) { combined.exists || self.app.staticTexts[text].exists }
        capture("InboxUnread")
        try tap(app.buttons["Mark all as read"])
        try confirm("Mark All as Read")
    }

    func inspectCreatorAndGifts(clip: String, studio: CommunityQASnapshot.Dancer, balance: Int) throws {
        try tap(app.buttons["Clips"])
        try tap(app.buttons["clip.card." + clip])
        try expect(app.buttons["Close player"], "Player", seconds: 15)
        try playerButton(studio.name)
        try expect(app.staticTexts["Creator"], "Creator card")
        capture("CreatorCard")
        try tap(app.buttons["View Profile"])
        try expect(app.staticTexts["@" + studio.handle], "Editorial creator profile")
        capture("CreatorProfile")
        try tap(app.buttons["Back"])
        try playerButton("Send a gift")
        for gift in ["Rainbow", "Winged Heart", "Microphone", "Victory Sign", "Goldfish", "Finger Heart", "Rose", "Bear"].enumerated() {
            try expect(app.buttons["\(gift.element), \(gift.offset < 4 ? 50 : 100) Coins"], "Gift option")
        }
        try tap(app.buttons["Winged Heart, 50 Coins"])
        try tap(app.buttons["Increase quantity"])
        capture("Gifts")
        try tap(app.buttons["Send"])
        let summary = app.staticTexts["50 Coins each · 100 Coins total"]
        try expect(summary, "Unit and total price")
        try expect(app.staticTexts["Send 2 × Winged Heart to " + studio.name + "?"], "Quantity, selected gift, and recipient")
        capture("GiftSpendConfirmation")
        try tap(app.buttons["Cancel"])
        try tap(app.buttons["Send"])
        try tap(app.buttons["Confirm"])
        try expect(app.staticTexts["You need \(100 - balance) more Coins."], "Exact wallet shortfall")
        capture("GiftInsufficientCoins")
        try tap(app.buttons["Open Wallet"])
        try expect(app.navigationBars["Wallet"], "Wallet opened from gift")
        guard !app.buttons["Continue"].isEnabled else { throw CommunityQAError("Purchases were enabled without a configured catalog.") }
        capture("GiftWallet")
        try back()
        try expect(summary, "Preserved selection for a fresh confirmation")
        capture("GiftWalletReturn")
        try tap(app.buttons["Cancel"])
        try back()
        try playerButton("Close player")
        try expect(app.buttons["clip.card." + clip], "Restored clip grid after closing the player")
    }

    func block(peer: String, peerID: String) throws {
        try openInbox(peer: peer)
        try openPeerMenu(peer: peer, id: peerID)
        capture("ProfileActions")
        try tap(app.buttons["Block"])
        try confirm("Block")
        try expect(app.staticTexts["No conversations yet"], "Blocked conversation removed", seconds: 20)
    }

    func unblockAndInspectLanguage(peer: String) throws {
        try tap(app.buttons["Profile"])
        try tap(app.buttons["Settings"])
        try tap(app.buttons["Blocked Accounts"])
        try expect(app.buttons[peer], "Only the blocked test peer")
        capture("BlockedAccounts")
        try tap(app.buttons["Unblock"])
        try confirm("Unblock")
        try expect(app.staticTexts["No blocked accounts yet"], "Account unblocked", seconds: 20)
        capture("BlockedAccountsEmpty")
        try back()
        try tap(buttonStarting("Language"))
        try expect(app.navigationBars["Language"], "Language page")
        try expect(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "English")).firstMatch, "English language")
        capture("Language")
        try back()
        try back()
    }

    func reportLast(peer: String, peerID: String) throws {
        try openInbox(peer: peer)
        try openPeerMenu(peer: peer, id: peerID)
        try tap(app.buttons["Report"])
        let reasons = ["Sexual Content", "Abusive Language", "Religious Discrimination", "Incorrect Content", "Gender Discrimination"]
        for reason in reasons { try expect(app.buttons[reason], "Report category " + reason) }
        capture("ReportCategories")
        try tap(app.buttons["Incorrect Content"])
        try expect(app.alerts["Report received"], "Acknowledged report", seconds: 20)
        capture("ReportReceipt")
        try tap(app.alerts.buttons["OK"])
    }

    func logOut() throws {
        try tap(app.buttons["Profile"])
        try tap(app.buttons["Settings"])
        try tap(app.buttons["Log Out"])
        try tap(app.alerts.buttons["Log Out"])
        try expect(app.textFields["auth.email"], "Signed-out state")
        app.terminate()
    }

    private func openPeerMenu(peer: String, id: String) throws {
        try tap(app.buttons["View " + peer + " profile"])
        try expect(app.staticTexts[handle(id)], "Verify isolated peer before moderation")
        try tap(app.buttons["More actions"])
    }

    private func handle(_ id: String) -> String { "@dancer_" + id.replacingOccurrences(of: "-", with: "") }

    private func confirm(_ title: String) throws {
        if app.sheets.buttons[title].waitForExistence(timeout: 2) { try tap(app.sheets.buttons[title]) }
        else {
            let matching = app.buttons.matching(NSPredicate(format: "label == %@", title))
            guard let item = matching.allElementsBoundByIndex.last(where: { $0.isHittable }) else {
                throw CommunityQAError("The confirmation button was not visible.")
            }
            try tap(item)
        }
    }

    private func playerButton(_ title: String) throws {
        let button = app.buttons[title]
        if !button.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
        }
        try tap(button)
    }

    private func buttonStarting(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    private func back() throws {
        let buttons = app.navigationBars.firstMatch.buttons
        let explicit = buttons["Back"]
        try tap(explicit.exists ? explicit : buttons.firstMatch)
    }

    private func enter(_ text: String, into field: XCUIElement) throws {
        try tap(field)
        field.typeText(text)
    }

    private func tap(_ element: XCUIElement) throws {
        let scroll = app.scrollViews.firstMatch
        if !element.exists { _ = element.waitForExistence(timeout: 2) }
        for _ in 0..<4 {
            if element.exists && element.isHittable { break }
            guard scroll.exists else { break }
            if element.exists && element.frame.midY < scroll.frame.minY + 44 { scroll.swipeDown() }
            else { scroll.swipeUp() }
        }
        guard element.exists, element.isEnabled, element.isHittable else {
            throw CommunityQAError("A required interaction was unreachable.")
        }
        element.tap()
    }

    private func expect(_ element: XCUIElement, _ name: String, seconds: TimeInterval = 8) throws {
        guard element.exists || element.waitForExistence(timeout: seconds) else { throw CommunityQAError(name + " did not appear.") }
    }

    private func wait(_ name: String, seconds: TimeInterval, until ready: @escaping () -> Bool) throws {
        let result = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in ready() }, object: nil)
        guard XCTWaiter.wait(for: [result], timeout: seconds) == .completed else {
            throw CommunityQAError(name + " was not observed.")
        }
    }
}

private struct CommunityQAError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private struct CommunityQASnapshot: Decodable {
    struct Dancer: Decodable { let id: String; let name: String; let handle: String; let city: String? }
    struct Work: Decodable { let id: String; let authorID: String; let status: String; let kind: String }
    struct Message: Decodable { let id: String; let senderID: String; let recipientID: String; let text: String; let read: Bool }
    struct Receipt: Decodable { let id: String }
    let dancers: [Dancer]
    let works: [Work]
    let messages: [Message]
    let following: [String]
    let followers: [String]
    let blocked: [String]
    let giftReceipts: [Receipt]
    let balance: Int
}

private actor CommunityQAAccount {
    nonisolated let email: String
    nonisolated let password: String
    private let key: String
    private let client: URLSession
    private var attemptedRegistration = false
    private var accountID: String?
    private var bearer: String?

    private struct Identity: Decodable { let email: String; let id: UUID }
    private struct Session: Decodable { let user: Identity; let access_token: String }

    init(role: String) throws {
        let env = ProcessInfo.processInfo.environment
        func get(_ key: String) -> String? { env[key] ?? env["TEST_RUNNER_" + key] }
        guard let address = get("GIGI_QA_" + role + "_EMAIL"),
              let secret = get("GIGI_QA_" + role + "_PASSWORD"),
              let key = get("GIGI_QA_PUBLIC_KEY") else {
            throw XCTSkip("Dedicated two-member QA credentials were not supplied.")
        }
        guard address.range(of: #"^gigi-qa-[0-9a-f]{32}@example\.com$"#, options: .regularExpression) != nil,
              (12...64).contains(secret.utf8.count), key.hasPrefix("sb_publishable_") else {
            throw CommunityQAError("Use run-specific Gigi QA addresses, passwords, and the public application key.")
        }
        email = address
        password = secret
        self.key = key
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 22
        configuration.timeoutIntervalForResource = 40
        client = URLSession(configuration: configuration)
    }

    func create() async throws -> String {
        guard try await authenticate() == nil else {
            throw CommunityQAError("The address is already in use. This run did not create or modify that account.")
        }
        attemptedRegistration = true
        let (data, code) = try await request("/functions/v1/register-account", [
            "email": email, "password": password, "data": ["consent": true, "agreement_revision": "2026-11-27"]
        ])
        guard code == 201 else {
            // A definitive rejection confers no ownership, even if the credentials later become valid.
            if (400..<500).contains(code) { attemptedRegistration = false }
            throw CommunityQAError("Temporary account registration returned HTTP \(code).")
        }
        let registered = try JSONDecoder().decode(Identity.self, from: data)
        guard registered.email == email else { throw CommunityQAError("The creation receipt named a different account.") }
        accountID = registered.id.uuidString.lowercased()
        guard let session = try await authenticate() else { throw CommunityQAError("The new temporary account could not sign in.") }
        bearer = session.access_token
        return registered.id.uuidString.lowercased()
    }

    func snapshot() async throws -> CommunityQASnapshot {
        guard let bearer else { throw CommunityQAError("The test account has no session.") }
        let (data, code) = try await request("/rest/v1/rpc/gigi_snapshot", [:], token: bearer)
        guard code == 200 else { throw CommunityQAError("Snapshot returned HTTP \(code).") }
        return try JSONDecoder().decode(CommunityQASnapshot.self, from: data)
    }

    func action(_ operation: String, _ fields: [String: String]) async throws -> CommunityQASnapshot {
        guard let bearer else { throw CommunityQAError("The test account has no session.") }
        let (data, code) = try await request("/rest/v1/rpc/gigi_action", ["operation": operation, "fields": fields], token: bearer)
        guard code == 200 else { throw CommunityQAError("The \(operation) action returned HTTP \(code).") }
        return try JSONDecoder().decode(CommunityQASnapshot.self, from: data)
    }

    func send(_ text: String, to recipient: String) async throws -> String {
        let id = UUID().uuidString.lowercased()
        _ = try await action("message", ["id": id, "recipientID": recipient, "text": text, "kind": "text"])
        return id
    }

    func verify(_ name: String, _ check: @Sendable (CommunityQASnapshot) -> Bool) async throws {
        for attempt in 0..<8 {
            if check(try await snapshot()) { return }
            if attempt < 7 { try await Task.sleep(for: .seconds(1)) }
        }
        throw CommunityQAError(name + " did not reach the authoritative account snapshot.")
    }

    func cleanup() async throws {
        guard attemptedRegistration else { return }
        var lastProblem = "The account could not be verified."
        for attempt in 0..<4 {
            do {
                if let session = try await authenticate() {
                    let (_, code) = try await request("/functions/v1/delete-account", ["confirm": true], token: session.access_token)
                    guard (200..<300).contains(code) else { throw CommunityQAError("Self-deletion returned HTTP \(code).") }
                    guard try await authenticate() == nil else { throw CommunityQAError("The deleted identity can still authenticate.") }
                    attemptedRegistration = false
                    return
                }
                if accountID != nil || attempt == 3 {
                    attemptedRegistration = false
                    return
                }
            } catch {
                lastProblem = (error as? CommunityQAError)?.message ?? "The service did not confirm cleanup."
            }
            if attempt < 3 { try await Task.sleep(for: .seconds(3)) }
        }
        throw CommunityQAError("Cleanup is unconfirmed for \(email). " + lastProblem)
    }

    private func authenticate() async throws -> Session? {
        let (bytes, code) = try await request("/auth/v1/token?grant_type=password", ["email": email, "password": password])
        if code == 400, let issue = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
           issue["error_code"] as? String == "invalid_credentials" { return nil }
        guard code == 200 else { throw CommunityQAError("QA authentication returned HTTP \(code).") }
        let session = try JSONDecoder().decode(Session.self, from: bytes)
        guard session.user.email == email, accountID == nil || session.user.id.uuidString.lowercased() == accountID else {
            throw CommunityQAError("The authenticated identity did not match this test account.")
        }
        return session
    }

    private func request(_ path: String, _ payload: [String: Any], token: String? = nil) async throws -> (Data, Int) {
        guard let url = URL(string: "https://kupmpskbsydgdgadjhvv.supabase.co" + path) else { throw CommunityQAError("Invalid Gigi service endpoint.") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await client.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CommunityQAError("The Gigi service did not respond.") }
        return (data, http.statusCode)
    }
}
