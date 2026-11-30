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
        if scope != .friends { _ = try await peer.send(hello, to: me) }

        let ui = CommunityUI(app: XCUIApplication()) { name, shot in
            let image = XCTAttachment(screenshot: shot)
            image.name = "Community-" + name
            image.lifetime = .keepAlways
            self.add(image)
        }
        do {
            if scope == .photo {
                let value = environment["GIGI_QA_CHAT_JPEG"] ?? environment["TEST_RUNNER_GIGI_QA_CHAT_JPEG"]
                guard let value, let jpeg = Data(base64Encoded: value), jpeg.starts(with: [0xff, 0xd8]) else {
                    throw CommunityQAError("Provide a licensed QA JPEG for the photo viewer.")
                }
                try await peer.sendPhoto(jpeg, to: me)
                try ui.leaveStudioPreview()
            }
            let clipID = environment["GIGI_QA_SAFETY_CLIP"] ?? environment["TEST_RUNNER_GIGI_QA_SAFETY_CLIP"]
            if scope == .safety {
                try ui.leaveStudioPreview()
            }
            try ui.signIn(email: member.email, password: member.password, owner: me)
            if scope == .friends {
                let directory = try await member.snapshot()
                let friend = try XCTUnwrap(directory.dancers.first { $0.handle == "aria.vale" })
                try ui.findFirstFriend(friend)
                try await member.verify("First friend saved") { $0.following == [friend.id] }
                _ = try await peer.send(hello, to: me)
                try ui.removeLastFriend(friend, keepingThreadWith: peerName, peerID: other)
                try await member.verify("Conversation retained after unfollowing") {
                    $0.following.isEmpty && $0.messages.contains { $0.senderID == other && $0.text == hello }
                }
                try ui.logOut()
                return
            }
            if scope == .photo {
                try ui.inspectChatPhoto(peer: peerName, peerID: other)
                try ui.logOut()
                return
            }
            if scope == .safety, let clipID {
                try await peer.verify("This run's peer-owned video fixture", attempts: 90) {
                    $0.works.contains { $0.id == clipID && $0.authorID == other && $0.kind == "video" && $0.status == "approved" }
                }
                try ui.reportPeerClip(id: clipID)
                try await member.verify("Only the selected video is reported") { !$0.works.contains { $0.id == clipID } && $0.reports.contains { $0.target == clipID } }
                try await peer.verify("Independent viewer retains the video") { $0.works.contains { $0.id == clipID } }
                ui.app.terminate()
                try ui.signIn(email: member.email, password: member.password, owner: me)
                try ui.withdrawReport()
                try await member.verify("Withdrawn video is visible again") { $0.works.contains { $0.id == clipID } && $0.reports.isEmpty }
                try ui.blockFromClip(clipID: clipID, peer: peerName, peerID: other)
                try ui.unblockAndInspectLanguage(peer: peerName, inspectLanguage: false)
                try ui.blockFromSearch(peer: peerName, peerID: other)
                try ui.unblockAndInspectLanguage(peer: peerName, inspectLanguage: false)
            }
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
            if scope == .full || scope == .remaining || scope == .creator {
                let snapshot = try await member.snapshot()
                guard let clip = snapshot.works.first(where: { $0.authorID == "41000000-0000-4000-8000-000000000001" && $0.kind == "video" && $0.status == "approved" }),
                      let studio = snapshot.dancers.first(where: { $0.id == clip.authorID }) else {
                    throw CommunityQAError("The editorial clip or its creator is unavailable.")
                }
                try ui.inspectCreator(clip: clip, studio: studio)
            }
            if scope != .creator {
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

private enum CommunityQAScope: String { case full, remaining, safety, creator, report, photo, friends }

@MainActor
private struct CommunityUI {
    let app: XCUIApplication
    let record: (String, XCUIScreenshot) -> Void

    func capture(_ title: String) { record(title, app.screenshot()) }

    func leaveStudioPreview() throws {
        app.launch()
        DevicePrompts.enterWelcome(in: app)
        DevicePrompts.finishExpiredSession(in: app)
        if app.textFields["auth.email"].exists { return }
        try tap(app.buttons["Profile"])
        try expect(app.staticTexts["@aria.vale"], "Identified studio preview session")
        try logOut()
    }

    func inspectChatPhoto(peer: String, peerID: String) throws {
        try openInbox(peer: peer)
        try tap(app.buttons["messages.thread." + peerID])
        try tap(app.buttons["Open photo"])
        let close = app.buttons["Close photo"]
        try expect(close, "Full-screen chat photo")
        var settledAt: TimeInterval?
        try wait("The full-size photograph", seconds: 25) {
            if !close.isHittable || self.app.activityIndicators.allElementsBoundByIndex.contains(where: { $0.isHittable }) {
                settledAt = nil
                return false
            }
            let now = ProcessInfo.processInfo.systemUptime
            if let settledAt { return now - settledAt >= 1 }
            settledAt = now
            return false
        }
        capture("ChatPhoto")
        try tap(close)
        try expect(app.buttons["Open photo"], "Restored conversation")
        try back()
    }

    func signIn(email: String, password: String, owner: String) throws {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        DevicePrompts.enterWelcome(in: app)
        DevicePrompts.finishExpiredSession(in: app)
        let emailField = app.textFields["auth.email"]
        try expect(emailField, "Signed-out account entry", seconds: 20)
        try enter(email, into: emailField)
        try enter(password, into: app.secureTextFields["auth.password"])
        let consent = app.buttons["Accept the Terms of Use and Privacy Policy"]
        if consent.value as? String != "Checked" { try tap(consent) }
        try tap(app.buttons["auth.submit"])
        try expect(app.buttons["Create a post"], "Authenticated Home", seconds: 45)
        let profile = app.buttons["Profile"]
        var availableSince: Date?
        try wait("Home after the system password prompt", seconds: 35) {
            if !profile.isHittable {
                availableSince = nil
                DevicePrompts.dismissPasswordSave(in: self.app)
                return false
            }
            let now = Date()
            if let availableSince { return now.timeIntervalSince(availableSince) >= 2 }
            availableSince = now
            return false
        }
        try tap(profile)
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
        let actions = app.buttons["chat.actions.toggle"]
        try tap(actions)
        try expect(app.buttons["chat.actions.photo"], "Photo message control")
        try tap(actions)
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
        try expect(app.buttons["View " + peer + " profile"], "Conversation profile link")
        capture("Inbox")
    }

    func findFirstFriend(_ dancer: CommunityQASnapshot.Dancer) throws {
        try tap(app.buttons["Messages"])
        let finder = app.buttons["messages.findDancers"]
        let friend = app.buttons["Message " + dancer.name]
        try expect(finder, "Welcome action for a member without friends")
        XCTAssertFalse(buttonStarting("Message ").exists)
        XCTAssertFalse(app.staticTexts["No conversations yet"].exists)
        capture("FriendWelcome")

        try tap(finder)
        try expect(app.navigationBars["Find Dancers"], "Dancer directory")
        capture("FriendDirectory")
        try enter(dancer.handle + "\n", into: app.searchFields.firstMatch)
        try tap(app.buttons["Follow " + dancer.name])
        try expect(app.buttons["Unfollow " + dancer.name], "Follow confirmed", seconds: 20)
        let closeSearch = app.navigationBars.firstMatch.buttons["Close"]
        if closeSearch.exists { try tap(closeSearch) }
        try back()
        try expect(friend, "First friend in the avatar row")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Message ")).count, 1)
        XCTAssertFalse(finder.exists)
        try expect(app.staticTexts["No conversations yet"], "A new friendship starts without messages")
        capture("FirstFriend")
    }

    func removeLastFriend(_ dancer: CommunityQASnapshot.Dancer, keepingThreadWith peer: String, peerID: String) throws {
        app.scrollViews.firstMatch.swipeDown()
        let thread = app.buttons["messages.thread." + peerID]
        try expect(thread, "Incoming conversation", seconds: 20)
        XCTAssertFalse(app.buttons["Message " + peer].exists)
        try tap(app.buttons["Message " + dancer.name])
        try tap(app.navigationBars.firstMatch.buttons["Profile"])
        try expect(app.staticTexts["@" + dancer.handle], "The followed dancer’s profile")
        try tap(app.buttons["Following"])
        try expect(app.buttons["Follow"], "Unfollow confirmed", seconds: 20)
        try tap(app.buttons["Back"].firstMatch)
        try back()
        try expect(app.buttons["messages.findDancers"], "Welcome card returns after removing the last friend")
        XCTAssertFalse(buttonStarting("Message ").exists)
        try expect(thread, "A conversation remains available without a friendship")
        try tap(thread)
        try expect(app.navigationBars.firstMatch.buttons[peer], "Open the historical conversation")
        try back()
    }

    func markNewMessageRead(_ text: String) throws {
        let combined = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        try wait("Realtime inbox update", seconds: 30) { combined.exists || self.app.staticTexts[text].exists }
        capture("InboxUnread")
        try tap(app.buttons["Mark all as read"])
        try confirm("Mark All as Read")
    }

    func inspectCreator(clip: CommunityQASnapshot.Work, studio: CommunityQASnapshot.Dancer) throws {
        try tap(app.buttons["Clips"])
        try tap(app.buttons["clip.card." + clip.id])
        try expect(app.buttons["Close player"], "Player", seconds: 15)
        try playerButton(studio.name)
        try expect(app.staticTexts["Creator"], "Creator card")
        capture("CreatorCard")
        try tap(app.buttons["View Profile"])
        try expect(app.staticTexts["@" + studio.handle], "Editorial creator profile")
        capture("CreatorProfile")
        try tap(app.buttons["Back"])
        try playerButton("Close player")
        try expect(app.buttons["clip.card." + clip.id], "Restored clip grid after closing the player")
    }

    func block(peer: String, peerID: String) throws {
        try openInbox(peer: peer)
        try openPeerMenu(peer: peer, id: peerID)
        capture("ProfileActions")
        try tap(app.buttons["Block"])
        try confirm("Block")
        try expect(app.alerts["Dancer blocked"], "Block receipt on the refreshed inbox", seconds: 20)
        capture("BlockReceipt")
        try tap(app.alerts.buttons["OK"])
        try expect(app.buttons["messages.findDancers"], "Welcome after blocking the only contact", seconds: 20)
        XCTAssertFalse(app.buttons["messages.thread." + peerID].exists)
    }

    func blockFromClip(clipID: String, peer: String, peerID: String) throws {
        try tap(app.buttons["Clips"])
        try tap(app.buttons["clip.card." + clipID])
        try playerButton(peer)
        try tap(app.buttons["View Profile"])
        try confirmPeerBlock(peerID)
        try expect(app.buttons["Popular"], "Block returns from the creator to the Clips root")
        XCTAssertFalse(app.buttons["clip.card." + clipID].exists)
    }

    func blockFromSearch(peer: String, peerID: String) throws {
        try tap(app.buttons["Home"])
        try tap(app.buttons["home.search"])
        try enter(peer, into: app.textFields["Search dancers, clips, and challenges"])
        try tap(app.buttons["search.dancer." + peerID])
        try confirmPeerBlock(peerID)
        try expect(app.buttons["home.search"], "Block returns to Home with the search intact")
        XCTAssertFalse(app.buttons["search.dancer." + peerID].exists)
    }

    private func confirmPeerBlock(_ peerID: String) throws {
        try expect(app.staticTexts[handle(peerID)], "Temporary member before blocking")
        try tap(app.buttons["More actions"])
        try tap(app.buttons["Block"])
        try confirm("Block")
        try expect(app.alerts["Dancer blocked"], "Single block receipt", seconds: 20)
        try tap(app.alerts.buttons["OK"])
    }

    func unblockAndInspectLanguage(peer: String, inspectLanguage: Bool = true) throws {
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
        if !inspectLanguage {
            try back()
            return
        }
        try tap(buttonStarting("Language"))
        try expect(app.navigationBars["Language"], "Language page")
        try expect(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "English")).firstMatch, "English language")
        capture("Language")
        try back()
        try back()
    }

    func reportPeerClip(id: String) throws {
        try tap(app.buttons["Clips"])
        try tap(app.buttons["All"])
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "clip.card."))
        let otherCards = cards.allElementsBoundByIndex.filter { $0.identifier != "clip.card." + id }
        let firstRemaining = try XCTUnwrap(otherCards.first?.identifier)
        try tap(app.buttons["clip.card." + id])
        try expect(app.buttons["player.report"], "Visible clip report button")
        try playerButton("player.report")
        try tap(app.buttons["Cancel"])
        try expect(app.buttons["player.surface"], "Cancel keeps the video open")
        try playerButton("player.report")
        try tap(app.buttons["Incorrect Content"])
        try expect(app.alerts["Report received"], "Video receipt", seconds: 20)
        capture("VideoReportReceipt")
        try tap(app.alerts.buttons["OK"])
        try expect(app.buttons["Popular"], "Returned to the Clips grid")
        try wait("Hidden reported video and reordered remaining cards", seconds: 12) {
            !self.app.buttons["clip.card." + id].exists && cards.count > 1 && cards.element(boundBy: 0).identifier != firstRemaining
        }
    }

    func withdrawReport() throws {
        try tap(app.buttons["Profile"])
        try tap(app.buttons["Settings"])
        try tap(app.buttons["Reported Items"])
        try expect(app.staticTexts["Incorrect Content"], "Report preserved in Settings")
        try tap(app.buttons["Withdraw report"])
        try confirm("Withdraw Report")
        try expect(app.staticTexts["No reported items"], "Withdrawal keeps the Settings page open", seconds: 15)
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
    let dancers: [Dancer]
    struct Report: Decodable { let target: String }
    let reports: [Report]
    let works: [Work]
    let messages: [Message]
    let following: [String]
    let followers: [String]
    let blocked: [String]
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

    func sendPhoto(_ jpeg: Data, to recipient: String) async throws {
        guard let accountID, let bearer else { throw CommunityQAError("The test sender has no session.") }
        let object = accountID + "/" + UUID().uuidString.lowercased() + ".jpg"
        let address = "https://kupmpskbsydgdgadjhvv.supabase.co/storage/v1/object/gigi-media/" + object
        var upload = URLRequest(url: try XCTUnwrap(URL(string: address)))
        upload.httpMethod = "POST"
        upload.setValue(key, forHTTPHeaderField: "apikey")
        upload.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        upload.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (_, response) = try await client.upload(for: upload, from: jpeg)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CommunityQAError("The test sender could not upload its photo.")
        }
        _ = try await action("message", ["id": UUID().uuidString.lowercased(), "recipientID": recipient,
                                         "kind": "image", "media": "storage:" + object, "text": ""])
    }

    func verify(_ name: String, attempts: Int = 8, _ check: @Sendable (CommunityQASnapshot) -> Bool) async throws {
        for attempt in 0..<attempts {
            if check(try await snapshot()) { return }
            if attempt + 1 < attempts { try await Task.sleep(for: .seconds(1)) }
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
