import Foundation
import XCTest

final class GigiCommunityJourneyTests: XCTestCase {
    @MainActor
    func testCommentAndClipReportDestinations() async throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        let requested = env["GIGI_QA_SAFETY_CLIP"] ?? env["TEST_RUNNER_GIGI_QA_SAFETY_CLIP"]
        guard let requested, let clipID = UUID(uuidString: requested)?.uuidString.lowercased() else {
            throw XCTSkip("Supply a temporary approved work for the comment report journey.")
        }
        let autoFillWasEnabled = try DevicePrompts.setLabAutoFill(false)
        addTeardownBlock { @MainActor in
            if autoFillWasEnabled { try DevicePrompts.setLabAutoFill(true) }
        }
        let member = try CommunityQAAccount(role: "COMMUNITY")
        let peer = try CommunityQAAccount(role: "PEER")
        guard member.email != peer.email else { throw CommunityQAError("Use distinct QA accounts.") }
        addTeardownBlock { try await peer.cleanup() }
        addTeardownBlock { try await member.cleanup() }
        let me = try await member.create()
        let other = try await peer.create()
        try await peer.verify("Approved video owned by this run's peer", attempts: 120) {
            $0.works.contains { $0.id == clipID && $0.authorID == other && $0.kind == "video" && $0.status == "approved" }
        }
        let source = try await peer.snapshot()
        let clip = try XCTUnwrap(source.works.first { $0.id == clipID })
        let sheetComment = UUID().uuidString.lowercased()
        let detailComment = UUID().uuidString.lowercased()
        let linkedComment = UUID().uuidString.lowercased()
        _ = try await peer.action("comment", ["id": clipID, "requestID": sheetComment, "text": "The turn lands on the last count."])
        _ = try await peer.action("comment", ["id": clipID, "requestID": detailComment, "text": "The final step follows the kick."])
        _ = try await peer.action("comment", ["id": clipID, "requestID": linkedComment, "text": "Keep the same timing on the way back."])

        let ui = CommunityUI(app: XCUIApplication()) { name, shot in
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = name
            attachment.lifetime = .keepAlways
            self.add(attachment)
        }
        do {
            try ui.signIn(email: member.email, password: member.password, owner: me)
            try ui.swipeToPeerClip(clip)
            try ui.reportComment(sheetComment, on: clip, from: .discussion)
            try await member.verify("Comment report retained the work and its other comment") {
                $0.works.contains { $0.id == clipID } && $0.reports.contains { $0.target == sheetComment }
                    && !$0.comments.contains { $0.id == sheetComment } && $0.comments.contains { $0.id == detailComment }
            }
            try ui.reportComment(detailComment, on: clip, from: .details)
            try await member.verify("Only the second reported comment was removed from the visible thread") {
                $0.works.contains { $0.id == clipID } && $0.reports.contains { $0.target == detailComment }
                    && !$0.comments.contains { $0.id == detailComment }
            }
            try ui.reportPlayingClip(clip)
            try await member.verify("The reported clip was hidden from its reporter") {
                !$0.works.contains { $0.id == clipID } && $0.reports.contains { $0.target == clipID }
            }
            _ = try await member.action("withdrawReport", ["id": clipID, "kind": "work"])
            try ui.reportComment(linkedComment, on: clip, from: .sharedLink)
            try await member.verify("Reporting from a shared link kept the video visible") {
                $0.works.contains { $0.id == clipID } && $0.reports.contains { $0.target == linkedComment }
            }
            try ui.reportPlayingClip(clip, fromDetails: true)
            try await peer.verify("The author retains the video and all three comments") {
                $0.works.contains { $0.id == clipID } && $0.comments.contains { $0.id == sheetComment }
                    && $0.comments.contains { $0.id == detailComment } && $0.comments.contains { $0.id == linkedComment }
            }
            try ui.logOut()
        } catch {
            if !ui.app.secureTextFields.firstMatch.exists { ui.capture("ReportDestinationFailure") }
            throw error
        }
    }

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
        let inboxJourney = scope == .friends || scope == .swipe
        let peerName = inboxJourney ? "Robin Porter" : "Studio Partner " + suffix
        let hello = inboxJourney ? "Are you joining the next practice?" : "Ready for practice " + suffix
        let reply = "See you in the studio " + suffix
        var profile = ["name": peerName, "city": "Lisbon", "bio": "Practicing footwork."]
        if inboxJourney, let portrait = environment["GIGI_QA_PORTRAIT_JPEG"] ?? environment["TEST_RUNNER_GIGI_QA_PORTRAIT_JPEG"],
           let jpeg = Data(base64Encoded: portrait) {
            profile["avatar"] = try await peer.uploadPhoto(jpeg)
        }
        _ = try await peer.action("profile", profile)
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
            if scope == .playerBlock {
                guard let clipID else { throw CommunityQAError("Supply the new peer's temporary clip for the player block journey.") }
                try await peer.verify("This run's peer owns the approved test clip", attempts: 120) {
                    $0.works.contains { $0.id == clipID && $0.authorID == other && $0.kind == "video" && $0.status == "approved" }
                }
                try ui.leaveStudioPreview()
                try ui.signIn(email: peer.email, password: peer.password, owner: other)
                try ui.openPlayer(id: clipID)
                XCTAssertFalse(ui.app.buttons["player.block"].exists)
                XCTAssertFalse(ui.app.buttons["player.report"].exists)
                try ui.closePlayer()
                try ui.logOut()
                try ui.signIn(email: member.email, password: member.password, owner: me)
                try ui.blockInPlayer(id: clipID, author: peerName)
                try await member.verify("The block hides the creator's works") {
                    $0.blocked.contains(other) && !$0.works.contains { $0.authorID == other }
                }
                try await peer.verify("The author retains the published clip") { $0.works.contains { $0.id == clipID } }
                try ui.logOut()
                return
            }
            if scope == .cover {
                let secondClipID = environment["GIGI_QA_SECOND_CLIP"] ?? environment["TEST_RUNNER_GIGI_QA_SECOND_CLIP"]
                guard let clipID, let secondClipID, clipID != secondClipID else {
                    throw CommunityQAError("Supply two different temporary clips for the cover actions journey.")
                }
                let ids = Set([clipID, secondClipID])
                try await peer.verify("Two approved clips owned by the new peer", attempts: 120) { snapshot in
                    ids.isSubset(of: Set(snapshot.works.filter {
                        $0.authorID == other && $0.kind == "video" && $0.status == "approved"
                    }.map(\.id)))
                }
                _ = try await member.action("like", ["id": secondClipID, "enabled": "true"])
                try ui.leaveStudioPreview()
                try ui.signIn(email: member.email, password: member.password, owner: me)
                try ui.reportFromCover(id: clipID)
                try await member.verify("Only the selected clip was reported") {
                    $0.reports.contains { $0.target == clipID } && !$0.works.contains { $0.id == clipID }
                        && $0.works.contains { $0.id == secondClipID } && !$0.blocked.contains(other)
                }
                try ui.blockFromCover(id: secondClipID, author: peerName)
                try await member.verify("The blocked creator's clips disappeared") {
                    $0.blocked.contains(other) && !$0.works.contains { $0.authorID == other }
                }
                try await peer.verify("Both original clips remain with the creator") { ids.isSubset(of: Set($0.works.map(\.id))) }
                try ui.logOut()
                return
            }
            if scope == .safety {
                try ui.leaveStudioPreview()
            }
            try ui.signIn(email: member.email, password: member.password, owner: me)
            if scope == .swipe {
                let newerPeer = try CommunityQAAccount(role: "RECENT_PEER")
                addTeardownBlock { try await newerPeer.cleanup() }
                let newerID = try await newerPeer.create()
                _ = try await newerPeer.action("profile", ["name": "Alex Mercer"])
                _ = try await newerPeer.send("Class starts at six.", to: me)
                _ = try await member.action("follow", ["id": other, "enabled": "true"])
                try ui.openInbox(peer: peerName)
                try ui.expectConversationOrder([newerID, other])
                try ui.performSwipeAction("pin", label: "Pin", peer: other, captureAs: "ConversationSwipe")
                try ui.expectConversationOrder([other, newerID])
                try await member.verify("Pinned conversation saved for the member") { $0.preference(other)?.pinnedAt != nil }
                try await peer.verify("Pin belongs only to the member") { $0.preference(me)?.pinnedAt == nil }

                try ui.performSwipeAction("read", label: "Mark Read", peer: other)
                try await member.verify("Only the selected peer’s incoming messages are read") {
                    $0.messages.contains { $0.senderID == other && $0.read } &&
                    $0.messages.contains { $0.senderID == newerID && !$0.read }
                }
                try ui.performSwipeAction("read", label: "Mark Unread", peer: other)
                try await member.verify("Private unread reminder saved") { $0.preference(other)?.markedUnread == true }
                try await peer.verify("Manual unread keeps the sender’s existing read receipt") {
                    $0.messages.contains { $0.text == hello && $0.read } && $0.preference(me)?.markedUnread != true
                }

                try ui.logOut()
                try ui.signIn(email: member.email, password: member.password, owner: me)
                try ui.openInbox(peer: peerName)
                try ui.expectConversationOrder([other, newerID])
                try ui.performSwipeAction("read", label: "Mark Read", peer: other)
                try await member.verify("Restored manual reminder can be cleared from its row") {
                    $0.preference(other)?.markedUnread != true
                }
                try ui.performSwipeAction("read", label: "Mark Unread", peer: other)
                try ui.markNewMessageRead(hello)
                try await member.verify("Mark all clears private reminders and incoming unread messages") {
                    $0.preference(other)?.markedUnread != true && $0.messages.allSatisfy(\.read)
                }
                try ui.performSwipeAction("read", label: "Mark Unread", peer: other)
                try ui.performSwipeAction("pin", label: "Unpin", peer: other)
                try ui.expectConversationOrder([newerID, other])
                try ui.openConversation(peer: other, containing: hello)
                try await member.verify("Opening the conversation clears its manual reminder") {
                    $0.preference(other)?.markedUnread != true && $0.preference(other)?.pinnedAt == nil
                }

                try ui.deleteChat(peer: other, confirm: false)
                try await member.verify("Cancel keeps the conversation") { $0.messages.contains { $0.text == hello } }
                try ui.deleteChat(peer: other, confirm: true)
                try ui.expectHiddenThread(peer: other, friendName: peerName)
                try await member.verify("Deleting hides only this member’s selected thread") {
                    !$0.messages.contains { $0.senderID == other } && $0.messages.contains { $0.senderID == newerID }
                }
                try await peer.verify("Other participant retains the original message") { $0.messages.contains { $0.text == hello } }

                let next = "The studio is open again."
                _ = try await peer.send(next, to: me)
                try ui.expectConversationOrder([other, newerID])
                try ui.openConversation(peer: other, containing: next, excluding: hello)
                try ui.beginDeleteChat(peer: other)
                let concurrentID = try await peer.send("One more rehearsal tomorrow.", to: me)
                try ui.finishDeleteChat(confirm: true)
                try await member.verify("A message arriving during confirmation survives the deletion") {
                    $0.messages.contains { $0.id == concurrentID } &&
                    !$0.messages.contains { $0.text == next || $0.text == hello }
                }
                try ui.openConversation(peer: other, containing: "One more rehearsal tomorrow.", excluding: next)
                try ui.logOut()
                return
            }
            if scope == .friends {
                let directory = try await member.snapshot()
                let friend = try XCTUnwrap(directory.dancers.first { $0.id == other })
                try ui.findFirstFriend(friend)
                try await member.verify("First friend saved") { $0.following == [friend.id] }
                _ = try await peer.send(hello, to: me)
                let latest = "I saved you a spot at the studio."
                _ = try await peer.send(latest, to: me)
                try ui.cancelMarkAllAsRead(peerID: other, preview: latest)
                try await member.verify("Cancel keeps both incoming messages unread") {
                    $0.messages.count == 2 && $0.messages.allSatisfy { !$0.read }
                }
                try ui.markNewMessageRead(latest)
                try await member.verify("Mark all as read keeps both messages and updates their read state") {
                    $0.messages.count == 2 && $0.messages.allSatisfy(\.read)
                }
                try ui.verifyReadThread(peerID: other, preview: latest)
                try ui.unfollowChatContact(friend)
                try await member.verify("Conversation retained after unfollowing") {
                    $0.following.isEmpty && $0.messages.contains { $0.senderID == other && $0.text == hello }
                }
                let second = try CommunityQAAccount(role: "RECENT_PEER")
                addTeardownBlock { try await second.cleanup() }
                let secondID = try await second.create()
                _ = try await second.send("The evening class is open.", to: me)
                try ui.expectConversationOrder([secondID, other])
                _ = try await peer.send("Let’s meet at the studio.", to: me)
                try ui.expectConversationOrder([other, secondID])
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
                if scope == .safety {
                    try ui.withdrawReport()
                    try await member.verify("Withdrawing the account report restores the peer") {
                        $0.reports.isEmpty && $0.dancers.contains { $0.id == other }
                    }
                }
            }
            try ui.logOut()
        } catch {
            // Do not capture an account form while credentials may be present.
            if !ui.app.secureTextFields.firstMatch.exists { ui.capture("Failure") }
            throw error
        }
    }
}

private enum CommunityQAScope: String { case full, remaining, safety, creator, report, photo, friends, swipe, cover, playerBlock }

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
        let field = app.descendants(matching: .any).matching(identifier: "chat.message.draft").firstMatch
        try expect(field, "Chat composer")
        try enter(reply, into: field)
        try back()
        try expect(app.staticTexts[handle(peerID)], "Return to the same peer profile")
        try tap(app.buttons["Message"])
        let restored = app.descendants(matching: .any).matching(identifier: "chat.message.draft").firstMatch
        try expect(restored, "Reopened composer")
        XCTAssertEqual(restored.value as? String, reply, "An unsent draft must survive leaving its conversation.")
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
        try expectCaughtUpNotice(captureAs: "EmptyInboxCaughtUp")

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

    func unfollowChatContact(_ dancer: CommunityQASnapshot.Dancer) throws {
        app.scrollViews.firstMatch.swipeDown()
        let thread = app.buttons["messages.thread." + dancer.id]
        try expect(thread, "Incoming conversation", seconds: 20)
        let contact = app.buttons["Message " + dancer.name]
        let contacts = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Message "))
        try expect(contact, "Followed conversation partner")
        XCTAssertEqual(contacts.count, 1, "A followed conversation partner appears only once.")
        try tap(contact)
        try tap(app.navigationBars.firstMatch.buttons["Profile"])
        try expect(app.staticTexts["@" + dancer.handle], "The followed dancer’s profile")
        try tap(app.buttons["Following"])
        try expect(app.buttons["Follow"], "Unfollow confirmed", seconds: 20)
        try tap(app.buttons["Back"].firstMatch)
        try back()
        XCTAssertFalse(app.buttons["messages.findDancers"].exists)
        try expect(contact, "The previous conversation supplies the only contact")
        XCTAssertEqual(contacts.count, 1)
        try expect(thread, "A conversation remains available without a friendship")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "messages.thread.")).count, 1)
        capture("ConversationContact")
        try tap(contact)
        try expect(app.navigationBars.firstMatch.buttons[dancer.name], "Contact opens the historical conversation")
        try back()
        try tap(thread)
        try expect(app.navigationBars.firstMatch.buttons[dancer.name], "Conversation row opens the same chat")
        try back()
    }

    func expectConversationOrder(_ ids: [String]) throws {
        app.scrollViews.firstMatch.swipeDown()
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "messages.thread."))
        try wait("Conversation rows in latest-message order", seconds: 20) {
            rows.allElementsBoundByIndex.map(\.identifier) == ids.map { "messages.thread." + $0 }
        }
        XCTAssertFalse(app.buttons["messages.findDancers"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Message ")).count, ids.count)
    }

    func markNewMessageRead(_ text: String) throws {
        let combined = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        try wait("Realtime inbox update", seconds: 30) { combined.exists || self.app.staticTexts[text].exists }
        capture("InboxUnread")
        try tap(app.buttons["Mark all as read"])
        let confirmation = app.alerts["Mark all conversations as read?"]
        try expect(confirmation, "Native mark-all confirmation")
        try tap(confirmation.buttons["Mark All as Read"])
    }

    func performSwipeAction(_ action: String, label: String, peer: String, captureAs name: String? = nil) throws {
        let row = app.buttons["messages.thread." + peer]
        try expect(row, "Conversation to swipe")
        row.swipeLeft(velocity: .slow)
        func trayButton(_ id: String, title: String) -> XCUIElement {
            let identified = app.buttons["messages." + id + "." + peer]
            return identified.exists ? identified : app.buttons[title].firstMatch
        }
        let button = trayButton(action, title: label)
        try expect(button, label + " swipe action")
        XCTAssertEqual(button.label, label)
        if let name {
            let read = trayButton("read", title: "Mark Read")
            let delete = trayButton("delete", title: "Delete Chat")
            try expect(read, "Read status action")
            try expect(delete, "Delete action")
            XCTAssertLessThan(button.frame.midX, read.frame.midX)
            XCTAssertLessThan(read.frame.midX, delete.frame.midX)
            capture(name)
        }
        try tap(button)
    }

    func openConversation(peer: String, containing text: String, excluding hidden: String? = nil) throws {
        try tap(app.buttons["messages.thread." + peer])
        try expect(app.staticTexts[text], "Visible chat message", seconds: 20)
        if let hidden { XCTAssertFalse(app.staticTexts[hidden].exists) }
        try back()
    }

    func expectHiddenThread(peer: String, friendName: String) throws {
        try wait("Hidden conversation row", seconds: 20) { !self.app.buttons["messages.thread." + peer].exists }
        try expect(app.buttons["Message " + friendName], "The followed dancer remains a quick contact")
    }

    func beginDeleteChat(peer: String) throws {
        try performSwipeAction("delete", label: "Delete Chat", peer: peer)
        try expect(app.staticTexts["Delete this conversation?"], "Deletion confirmation")
    }

    func finishDeleteChat(confirm deletion: Bool) throws {
        try confirm(deletion ? "Delete" : "Cancel")
    }

    func deleteChat(peer: String, confirm deletion: Bool) throws {
        try beginDeleteChat(peer: peer)
        try finishDeleteChat(confirm: deletion)
    }

    func cancelMarkAllAsRead(peerID: String, preview: String) throws {
        app.scrollViews.firstMatch.swipeDown()
        let thread = app.buttons["messages.thread." + peerID]
        try wait("Latest unread conversation", seconds: 20) { thread.exists && thread.label.contains(preview) }
        try tap(app.buttons["Mark all as read"])
        let confirmation = app.alerts["Mark all conversations as read?"]
        try expect(confirmation, "Native mark-all confirmation")
        capture("MarkAllConfirmation")
        try tap(confirmation.buttons["Cancel"])
        try expect(thread, "Unread conversation after cancelling")
    }

    func verifyReadThread(peerID: String, preview: String) throws {
        let thread = app.buttons["messages.thread." + peerID]
        try expect(thread, "Read conversation remains in the inbox")
        XCTAssertTrue(thread.label.contains(preview))
        try expectCaughtUpNotice(captureAs: "ReadInboxCaughtUp")
        try expect(thread, "Read conversation remains after dismissing the notice")
    }

    private func expectCaughtUpNotice(captureAs name: String) throws {
        try tap(app.buttons["Mark all as read"])
        let notice = app.alerts["All caught up"]
        try expect(notice, "Native caught-up notice")
        try expect(notice.staticTexts["All your messages are already read."], "Caught-up explanation")
        capture(name)
        try tap(notice.buttons["OK"])
    }

    func inspectCreator(clip: CommunityQASnapshot.Work, studio: CommunityQASnapshot.Dancer) throws {
        try tap(app.buttons["Clips"])
        try tap(app.buttons["clip.card." + clip.id])
        try expect(app.buttons["Close player"], "Player", seconds: 15)
        try playerButton(studio.name)
        try expect(app.staticTexts["Creator"], "Creator card")
        XCTAssertFalse(app.buttons["Message"].exists, "The editorial creator menu should only show supported actions.")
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
        try acknowledgeBlock(captureAs: "BlockReceipt")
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
        try acknowledgeBlock(captureAs: "ProfileBlockReceipt")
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

    func swipeToPeerClip(_ clip: CommunityQASnapshot.Work) throws {
        try tap(app.buttons["Clips"])
        try tap(app.buttons["All"])
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "clip.card."))
        let targetCard = app.buttons["clip.card." + clip.id]
        let grid = app.scrollViews.firstMatch
        for _ in 0..<12 where !targetCard.exists && grid.exists { grid.swipeUp() }
        try expect(targetCard, "Temporary clip on the grid")
        let available = cards.allElementsBoundByIndex
        guard available.count > 1, let index = available.firstIndex(where: { $0.identifier == "clip.card." + clip.id }) else {
            throw CommunityQAError("The temporary clip must have a grid neighbor.")
        }
        let start = index == 0 ? 1 : index - 1
        try tap(available[start])
        try expect(app.buttons["player.surface"], "Neighboring clip opened")
        let down = start > index
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: down ? 0.28 : 0.70))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: down ? 0.75 : 0.24))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
        try expectPlayingClip(clip)
    }

    private func expectPlayingClip(_ clip: CommunityQASnapshot.Work) throws {
        let surface = app.buttons["player.surface"]
        try wait("Player showing " + clip.caption, seconds: 15) { surface.exists && surface.value as? String == clip.caption }
    }

    enum CommentEntry: String { case discussion, details, sharedLink }

    func reportComment(_ id: String, on clip: CommunityQASnapshot.Work, from entry: CommentEntry) throws {
        switch entry {
        case .discussion: try playerButton("player.comments")
        case .details: try playerButton("player.details")
        case .sharedLink:
            try expect(app.buttons["Popular"], "Clips root before opening another video")
            let otherCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@",
                                                              "clip.card.", "clip.card." + clip.id)).firstMatch
            try tap(otherCard)
            let surface = app.buttons["player.surface"]
            try expect(surface, "An unrelated video before opening the shared link")
            XCTAssertNotEqual(surface.value as? String, clip.caption)
            let link = try XCTUnwrap(URL(string: "gigi://work/" + clip.id))
            XCUIDevice.shared.system.open(link)
        }
        let title = entry == .discussion ? "Comments" : "Discussion"
        try expect(app.staticTexts[title], "Current work discussion", seconds: 25)
        let menu = app.buttons["discussion.options." + id]
        try tap(menu)
        if entry == .discussion {
            try expect(app.buttons["Block Dancer"], "Block the comment author")
            try expect(app.buttons["Report Dancer"], "Report the comment author")
            try expect(app.buttons["Report Comment"], "Report this comment")
            capture("CommentReportActions")
        }
        try tap(app.buttons["Report Comment"])
        try expectReportReasons(title: "Report Comment")
        if entry == .discussion { capture("CommentReportReasons") }
        try tap(app.buttons["Cancel"])
        try expect(menu, "Cancelling a comment report retained the discussion")
        try tap(menu)
        try tap(app.buttons["Report Comment"])
        try tap(app.buttons["Incorrect Content"])
        try acknowledgeReport(captureAs: "CommentReportReceipt-" + entry.rawValue)
        try expectPlayingClip(clip)
        XCTAssertFalse(app.staticTexts[title].exists)
        capture("PlayerAfterCommentReport-" + entry.rawValue)
        try playerButton("player.comments")
        try expect(app.staticTexts["Comments"], "Discussion reopened on the same clip")
        XCTAssertFalse(menu.exists, "The reported comment must stay hidden after dismissal.")
        try tap(app.buttons["Close"])
        try expectPlayingClip(clip)
    }

    func reportPlayingClip(_ clip: CommunityQASnapshot.Work, fromDetails: Bool = false) throws {
        try expectPlayingClip(clip)
        if fromDetails {
            try playerButton("player.details")
            try tap(app.buttons["Work options"])
            try tap(app.buttons["Report Work"])
        } else {
            try playerButton("player.report")
        }
        try expectReportReasons(title: "Report Work")
        capture(fromDetails ? "WorkDetailsReportReasons" : "PlayerReportReasons")
        try tap(app.buttons["Incorrect Content"])
        try acknowledgeReport(captureAs: fromDetails ? "WorkDetailsReportReceipt" : "PlayerReportReceipt")
        try expect(app.buttons["Popular"], "Returned to the originating Clips grid")
        XCTAssertFalse(app.buttons["clip.card." + clip.id].exists)
        XCTAssertFalse(app.buttons["player.surface"].exists)
        capture("GridAfterClipReport")
    }

    func reportFromCover(id: String) throws {
        try tap(app.buttons["Clips"])
        let all = app.buttons["All"]
        try tap(all)
        let card = app.buttons["clip.card." + id]
        let more = app.buttons["clip.more." + id]
        try expect(more, "More button on the temporary video")
        XCTAssertGreaterThan(more.frame.midX, card.frame.midX)
        XCTAssertLessThan(more.frame.midY, card.frame.midY)
        XCTAssertGreaterThanOrEqual(more.frame.width, 44)
        XCTAssertGreaterThanOrEqual(more.frame.height, 44)
        capture("ClipCoverMoreButton")
        try tap(more)
        try expect(app.buttons["Block Dancer"], "Cover actions for the creator")
        try expect(app.buttons["Report Clip"], "Cover actions for the video")
        XCTAssertFalse(app.buttons["player.surface"].exists)
        capture("ClipCoverActions")
        try tap(app.buttons["Close"])
        try tap(more)
        try tap(app.buttons["Report Clip"])
        try expectReportReasons(title: "Report Work")
        try tap(app.buttons["Cancel"])
        XCTAssertTrue(all.isSelected)
        try expect(card, "Cancelling the report retained the cover")
        try tap(more)
        try tap(app.buttons["Report Clip"])
        try tap(app.buttons["Incorrect Content"])
        try acknowledgeReport(captureAs: "ClipCoverReportReceipt")
        XCTAssertTrue(all.isSelected)
        XCTAssertFalse(card.exists)
        XCTAssertFalse(app.buttons["player.surface"].exists)
    }

    func closePlayer() throws { try playerButton("player.close") }

    func openPlayer(id: String) throws {
        try tap(app.buttons["Clips"])
        try tap(app.buttons["All"])
        try tap(app.buttons["clip.card." + id])
        try expect(app.buttons["player.surface"], "Opened the temporary clip")
    }

    func blockInPlayer(id: String, author: String) throws {
        try openPlayer(id: id)
        let surface = app.buttons["player.surface"]
        let original = try XCTUnwrap(surface.value as? String)
        let block = app.buttons["player.block"]
        try expect(block, "Direct block control")
        XCTAssertEqual(block.label, "Block Dancer")
        XCTAssertFalse(app.buttons["Clip options"].exists)
        capture("PlayerBlockControl")
        try playerButton("player.report")
        try expectReportReasons(title: "Report Work")
        try tap(app.buttons["Cancel"])
        try playerButton("player.block")
        let title = app.staticTexts["Block " + author + "?"]
        try expect(title, "Confirm the current video's creator")
        capture("PlayerBlockConfirmation")
        try tap(app.buttons["Cancel"])
        try wait("Cancelled block keeps the original clip", seconds: 10) { surface.exists && surface.value as? String == original }
        try playerButton("player.block")
        try expect(title, "Confirm the same creator")
        try tap(app.buttons["block.confirm"])
        try acknowledgeBlock(captureAs: "PlayerBlockReceipt")
        XCTAssertTrue(app.buttons["All"].isSelected)
        XCTAssertFalse(surface.exists)
        XCTAssertFalse(app.buttons["clip.card." + id].exists)
    }

    func blockFromCover(id: String, author: String) throws {
        let popular = app.buttons["Popular"]
        try tap(popular)
        let more = app.buttons["clip.more." + id]
        let grid = app.scrollViews.firstMatch
        for _ in 0..<10 where !(more.exists && more.isHittable) && grid.exists { grid.swipeUp() }
        try tap(more)
        try tap(app.buttons["Block Dancer"])
        let title = app.staticTexts["Block " + author + "?"]
        try expect(title, "Confirm the selected cover's creator")
        try tap(app.buttons["Cancel"])
        XCTAssertTrue(popular.isSelected)
        try tap(more)
        try tap(app.buttons["Block Dancer"])
        try expect(title, "Reopened creator confirmation")
        try tap(app.buttons["block.confirm"])
        try acknowledgeBlock(captureAs: "ClipCoverBlockReceipt")
        XCTAssertTrue(popular.isSelected)
        XCTAssertFalse(more.exists)
        XCTAssertFalse(app.buttons["player.surface"].exists)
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
        try acknowledgeReport(captureAs: "VideoReportReceipt")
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
        try expect(app.staticTexts["Withdraw this report?"], "Withdrawal confirmation")
        capture("WithdrawReportConfirmation")
        try tap(app.buttons["Cancel"])
        try expect(app.staticTexts["Incorrect Content"], "Cancelled withdrawal preserves the report")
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
        try expectReportReasons(title: "Report Type")
        capture("ReportCategories")
        try tap(app.buttons["Incorrect Content"])
        try acknowledgeReport(captureAs: "ReportReceipt")
    }

    private func expectReportReasons(title: String) throws {
        try expect(app.staticTexts[title], "Report reason chooser for " + title)
        for reason in ["Sexual Content", "Abusive Language", "Religious Discrimination", "Incorrect Content", "Gender Discrimination"] {
            try expect(app.buttons[reason], "Report category " + reason)
        }
    }

    private func acknowledgeBlock(captureAs name: String) throws {
        try acknowledgeReceipt(id: "block.receipt", title: "Dancer blocked", captureAs: name)
    }

    private func acknowledgeReport(captureAs name: String) throws {
        try acknowledgeReceipt(id: "report.receipt", title: "Report received", captureAs: name)
    }

    private func acknowledgeReceipt(id: String, title: String, captureAs name: String) throws {
        let receipt = app.descendants(matching: .any).matching(identifier: id).firstMatch
        try expect(receipt, title + " panel", seconds: 20)
        try expect(receipt.staticTexts[title], title + " title")
        let acknowledge = receipt.buttons["OK"]
        try expect(acknowledge, title + " acknowledgement")
        capture(name)
        try tap(acknowledge)
        try wait("Acknowledged receipt disappears", seconds: 8) { !receipt.exists }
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
        // Restart the player's control timeout before inspecting a transient button.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
        try wait("Hittable player control " + title, seconds: 8) { button.exists && button.isHittable }
        button.tap()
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
    struct Work: Decodable { let id: String; let authorID: String; let status: String; let kind: String; let caption: String }
    struct Comment: Decodable { let id: String }
    let comments: [Comment]
    struct Message: Decodable { let id: String; let senderID: String; let recipientID: String; let text: String; let read: Bool }
    let dancers: [Dancer]
    struct Report: Decodable { let target: String }
    let reports: [Report]
    let works: [Work]
    let messages: [Message]
    let following: [String]
    let followers: [String]
    let blocked: [String]
    struct ThreadPreference: Decodable { let peerID: String; let pinnedAt: String?; let markedUnread: Bool }
    let threadPreferences: [ThreadPreference]?

    func preference(_ id: String) -> ThreadPreference? {
        threadPreferences?.first { $0.peerID == id }
    }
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

    func uploadPhoto(_ jpeg: Data) async throws -> String {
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
        return "storage:" + object
    }

    func sendPhoto(_ jpeg: Data, to recipient: String) async throws {
        let image = try await uploadPhoto(jpeg)
        _ = try await action("message", ["id": UUID().uuidString.lowercased(), "recipientID": recipient,
                                         "kind": "image", "media": image, "text": ""])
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
