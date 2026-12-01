import AVFoundation
import Foundation
import UIKit
import Vision
import XCTest

final class GigiJourneyTests: XCTestCase {
    @MainActor private lazy var app = XCUIApplication()
    @MainActor private var enteringVisibleCredential = false
    @MainActor private var registrationStarted = false
    @MainActor private var deletionAcknowledged = false

    @MainActor
    func testDanceCommunityJourney() async throws {
        let account = try await prepareAccount()
        do {
            try signOutStudioForJourney()
            try welcome()
            try agreementsAndValidation()
            try registerAndConfirm(account)
            try enterRetainedAccount(account)
            try await memberJourney(account)
        } catch {
            attach("JourneyFailure")
            throw error
        }
    }

    @MainActor
    func testWelcomeAndAccountForms() throws {
        continueAfterFailure = false
        func checkCredentials(_ secureFields: [String]) {
            XCTAssertEqual(app.textFields.allElementsBoundByIndex.map(\.identifier), ["auth.email"])
            XCTAssertEqual(app.secureTextFields.allElementsBoundByIndex.map(\.identifier), secureFields)
            let recovery = NSPredicate(format: "identifier == %@ OR label ==[c] %@", "auth.forgotPassword", "Forgot password?")
            XCTAssertFalse(app.buttons.matching(recovery).firstMatch.exists)
        }
        try welcome()
        checkCredentials(["auth.password"])
        let consent = app.buttons["Accept the Terms of Use and Privacy Policy"]
        XCTAssertEqual(consent.value as? String, "Unchecked")
        try agreementsAndValidation()
        try revealAndTap(app.buttons["auth.mode.register"], "Switch to sign-up")
        try expect(app.secureTextFields["auth.confirmation"], "Secure confirmation field")
        checkCredentials(["auth.password", "auth.confirmation"])
        try capturePage("SignUp")
        try revealAndTap(app.buttons["auth.submit"], "Submit empty sign-up")
        try expect(app.alerts.staticTexts["Enter a valid email address."], "Empty sign-up alert")
        try tap(app.alerts.buttons["OK"], "Dismiss sign-up alert")
        let email = app.textFields["auth.email"]
        try enter("studio.entry@example.com", into: email, name: "Email retained across pages")
        try revealAndTap(consent, "Choose consent")
        try revealAndTap(app.buttons["Privacy Policy"], "Read the policy from sign-up")
        try expect(app.descendants(matching: .any).matching(identifier: "agreement.online").firstMatch, "Sign-up policy", timeout: 15)
        try tap(app.buttons["Done"], "Close sign-up policy")
        XCTAssertEqual(email.value as? String, "studio.entry@example.com")
        XCTAssertEqual(consent.value as? String, "Checked")
        try revealAndTap(app.buttons["auth.mode.signIn"], "Switch to sign-in")
        XCTAssertEqual(email.value as? String, "studio.entry@example.com")
        XCTAssertEqual(consent.value as? String, "Checked")
    }

    @MainActor
    func testRegistrationReturnsToSignIn() async throws {
        let account = try await prepareAccount()
        do {
            try launchAccountEntry()
            try registerAndConfirm(account)
            guard try await account.session() != nil else { throw JourneyIssue("The newly registered account could not authenticate.") }
            let consent = app.buttons["Accept the Terms of Use and Privacy Policy"]
            if consent.value as? String == "Checked" { try revealAndTap(consent, "Leave sign-in consent unchecked") }
            try enter(account.password, into: app.secureTextFields["auth.password"], name: "Sign-in password")
            try revealAndTap(app.buttons["auth.submit"], "Attempt sign-in before consent")
            try expect(app.alerts.staticTexts["Read and accept the Terms of Use and Privacy Policy to continue."], "Missing sign-in consent")
            try tap(app.alerts.buttons["OK"], "Keep the sign-in form")
            try revealAndTap(consent, "Accept sign-in agreements")
            try revealAndTap(app.buttons["auth.submit"], "Sign in with retained values")
            try expect(app.buttons["Create a post"], "Authenticated home", timeout: 45)
            try waitForHome(needsSearch: false)
            try tap(app.buttons["Profile"], "Open the temporary account")
            try revealAndTap(app.buttons["Settings"], "Open account settings")
            try revealAndTap(app.buttons["Log Out"], "Log out of the temporary account")
            try tap(app.alerts.buttons["Log Out"], "Confirm logout")
            try expect(app.textFields["auth.email"], "Return to sign-in")
        } catch {
            attach("RegistrationFailure")
            throw error
        }
    }

    @MainActor
    func testRegisteredMemberJourney() async throws {
        let account = try await prepareAccount()
        do {
            try signOutStudioForJourney()
            registrationStarted = true
            try await account.register()
            try launchAccountEntry()
            try enter(account.email, into: app.textFields["auth.email"], name: "Member email")
            try enter(account.password, into: app.secureTextFields["auth.password"], name: "Member password")
            let consent = app.buttons["Accept the Terms of Use and Privacy Policy"]
            if consent.value as? String != "Checked" { try revealAndTap(consent, "Sign-in consent") }
            try revealAndTap(app.buttons["auth.submit"], "Sign in")
            try expect(app.buttons["Create a post"], "Authenticated Home", timeout: 45)
            let environment = ProcessInfo.processInfo.environment
            let scope = environment["GIGI_QA_MEMBER_SCOPE"] ?? environment["TEST_RUNNER_GIGI_QA_MEMBER_SCOPE"]
            try waitForHome(needsSearch: scope != "publishing")
            attach("Home")
            try await memberJourney(account, publishingOnly: scope == "publishing")
        } catch {
            attach("MemberJourneyFailure")
            throw error
        }
    }

    @MainActor
    func testDashboardPasswordAccountCanSignIn() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let id = environment["GIGI_QA_DASHBOARD_ID"] ?? environment["TEST_RUNNER_GIGI_QA_DASHBOARD_ID"] else {
            throw XCTSkip("This test requires a confirmed password account created in the Gigi dashboard.")
        }
        continueAfterFailure = false
        let account = try JourneyAccount()
        let session = try await account.session()
        let expectedID = try XCTUnwrap(UUID(uuidString: id))
        XCTAssertEqual(session?.user.id, expectedID)
        let autoFillWasEnabled = try DevicePrompts.setLabAutoFill(false)
        addTeardownBlock { @MainActor in
            if autoFillWasEnabled { try DevicePrompts.setLabAutoFill(true) }
        }
        try launchAccountEntry()
        try enter(account.email, into: app.textFields["auth.email"], name: "Dashboard account email")
        try enter(account.password, into: app.secureTextFields["auth.password"], name: "Dashboard account password")
        let submit = app.buttons["auth.submit"]
        try revealAndTap(submit, "Sign in before accepting the agreements")
        try expect(app.alerts.staticTexts["Read and accept the Terms of Use and Privacy Policy to continue."], "Agreement alert")
        try tap(app.alerts.buttons["OK"], "Dismiss agreement alert")
        try revealAndTap(app.buttons["Accept the Terms of Use and Privacy Policy"], "Accept agreements")
        try revealAndTap(submit, "Sign in with dashboard credentials")
        try expect(app.buttons["Create a post"], "Signed-in Home", timeout: 45)
        try waitForHome()
        try tap(app.buttons["Profile"], "Open profile")
        let handle = "@dancer_" + expectedID.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        try expect(app.staticTexts[handle], "Profile belongs to the dashboard identity")
        try checkWalletBalance(0)
        try revealAndTap(app.buttons["Settings"], "Open settings")
        try revealAndTap(app.buttons["Log Out"], "Log out")
        try tap(app.alerts.buttons["Log Out"], "Confirm logout")
        try expect(app.textFields["auth.email"], "Returned to sign-in")
    }

    @MainActor
    func testSavedSessionShowsSignInAfterRelaunch() throws {
        try startStudioSession()
        app.terminate()
        try welcome()
        try expect(app.buttons["auth.mode.register"], "Registration link on returning member sign-in")
    }

    @MainActor
    func testStudioCommunityPreview() throws {
        try startStudioSession()
        try expect(app.buttons["Play Bounce from the shoulders"], "Featured dance tutorial")
        try capturePage("StudioHome")
        try tap(app.buttons["View Blair Ellis"], "Open a recommended creator")
        try expect(app.staticTexts["@blair.ellis"], "Creator identity")
        try capturePage("StudioCreator")
        try revealAndTap(app.buttons["Photos"], "Creator photographs")
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "clip.card."))
        try expect(app.buttons["A side stretch between rehearsals, Contemporary"], "Creator photograph")
        try revealAndTap(app.buttons["Back"].firstMatch, "Return from creator profile")
        try tap(app.buttons["Clips"], "Short videos")
        try tap(app.buttons["All"], "Chronological clips")
        try expect(cards.element(boundBy: 3), "Populated video grid", timeout: 20)
        try capturePage("StudioClips")
        try tap(app.buttons["Popular"], "Popular videos")
        try expect(cards.element(boundBy: 2), "Popular video grid")
        try capturePage("StudioPopular")
        let portrait = app.buttons.matching(NSPredicate(format: "label == %@", "Watch clip: Reach past the next step, Modern")).firstMatch
        for _ in 0..<4 {
            if portrait.exists && portrait.frame.midY < app.frame.maxY - 100 && portrait.frame.midY > 80 { break }
            app.scrollViews.firstMatch.swipeUp()
        }
        try revealAndTap(portrait, "Play the portrait dance performance")
        let elapsed = app.staticTexts["player.elapsed"]
        try expect(elapsed, "Playback controls", timeout: 20)
        try waitUntil("Downloaded dance video to advance", timeout: 25) {
            elapsed.exists && !elapsed.label.isEmpty && elapsed.label != "0:00"
        }
        try tap(app.buttons["player.toggle"], "Pause the performance")
        try capturePage("StudioPlayer")
        try tap(app.buttons["player.comments"], "Open discussion")
        try expect(app.staticTexts["The way the arms keep moving through the turn!"], "Cast discussion")
        try capturePage("StudioComments")
        try tap(app.buttons["Close"], "Close discussion")
        try tap(app.buttons["Close player"], "Close player")
        try tap(app.buttons["Messages"], "Studio inbox")
        try expect(app.buttons["Message Blair Ellis"], "Studio conversation")
        try capturePage("StudioInbox")
        try tap(app.buttons["Message Blair Ellis"], "Open rehearsal conversation")
        try expect(app.staticTexts["I saved your studio loop. Was the lift on seven?"], "Rehearsal messages")
        try capturePage("StudioChat")
        try back()
        try tap(app.buttons["Profile"], "Preview profile")
        try expect(app.staticTexts["@aria.vale"], "Preview account identity")
        try capturePage("StudioProfile")
        try verifyArtworkEdge(atBottom: false, minimumBrightness: 12)
        let following = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Following")).firstMatch
        try revealAndTap(following, "Following list")
        try expect(app.buttons["Blair Ellis"], "A followed studio creator")
        try capturePage("StudioFollowing")
        try back()
        try revealAndTap(app.buttons["Saved"], "Open saved work")
        try expect(app.buttons["Travel through the turn, Lyrical"], "A saved dance performance")
        try tap(app.buttons["Home"], "Return to Home")
        try tap(app.buttons["home.search"], "Find the archived challenge")
        let challengeSearch = app.textFields["Search dancers, clips, and challenges"]
        try enter("Footwork Exchange", into: challengeSearch, name: "Archived challenge name")
        if app.keyboards.buttons["Search"].isHittable { app.keyboards.buttons["Search"].tap() }
        try revealAndTap(app.buttons["search.challenge.42000000-0000-4000-8000-000000000001"], "Open the original challenge")
        let entry = app.buttons.matching(NSPredicate(format: "label == %@", "Watch clip: Red kicks on the night court, Hip-Hop")).firstMatch
        try reveal(entry, "A cast challenge entry")
        try capturePage("StudioChallenge")
        try back()

    }

    @MainActor
    func testChatCallPreviews() throws {
        try openStudioChat()
        let draft = app.descendants(matching: .any).matching(identifier: "chat.message.draft").firstMatch
        let toggle = app.buttons["chat.actions.toggle"]
        let photo = app.buttons["chat.actions.photo"]
        let voice = app.buttons["chat.call.voice"]
        let video = app.buttons["chat.call.video"]
        try expect(toggle, "Composer actions button")
        XCTAssertFalse(photo.exists)
        XCTAssertFalse(voice.exists)
        XCTAssertFalse(video.exists)

        try tap(toggle, "Show composer actions")
        for action in [photo, voice, video] {
            try expect(action, "Action in the tray")
            XCTAssertGreaterThan(action.frame.midY, toggle.frame.midY)
        }
        XCTAssertEqual(voice.label, "Voice Call")
        XCTAssertEqual(video.label, "Video Call")
        XCTAssertLessThan(photo.frame.midX, voice.frame.midX)
        XCTAssertLessThan(voice.frame.midX, video.frame.midX)
        try capturePage("ChatCallActions")
        try tap(toggle, "Collapse composer actions")
        try waitUntil("Collapsed actions") { !photo.exists && !voice.exists && !video.exists }
        try tap(toggle, "Reopen composer actions")
        try revealAndTap(draft, "Focus the conversation draft")
        if !app.buttons["Send message"].isEnabled {
            draft.typeText("Count the last eight")
        }
        let draftText = try XCTUnwrap(draft.value as? String)
        try waitUntil("Focusing the draft to close the actions") { !photo.exists && !voice.exists && !video.exists }

        try tap(toggle, "Open actions from the composer")
        try tap(photo, "Choose a photo")
        try cancelChatPhotoPicker()
        try expect(toggle, "Conversation after photo cancellation")
        XCTAssertFalse(photo.exists)
        XCTAssertEqual(draft.value as? String, draftText)

        for (mode, title) in [("voice", "Voice Call"), ("video", "Video Call")] {
            let entry = app.buttons["chat.call." + mode]
            try tap(toggle, "Open actions for " + title)
            try tap(entry, title)
            if mode == "video" { try dismissCameraPrompts() }
            let callScreen = app.descendants(matching: .any).matching(identifier: "chat.call.screen").firstMatch
            let header = callScreen.staticTexts["chat.call.nickname"]
            try waitUntil("Call header to become visible") { header.exists && header.isHittable }
            attach(mode == "voice" ? "ChatVoiceCall" : "ChatVideoCall")
            XCTAssertEqual(header.label, "Blair Ellis")
            let nicknames = callScreen.staticTexts.matching(NSPredicate(format: "label == %@", "Blair Ellis"))
            try waitUntil("Exactly one visible nickname") {
                nicknames.allElementsBoundByIndex.filter(\.isHittable).count == 1
            }
            let modeTitles = ["Voice preview", "Video preview", "Voice Call", "Video Call"]
            let extraTitles = callScreen.staticTexts.matching(NSPredicate(format: "label IN[c] %@", modeTitles))
            XCTAssertFalse(extraTitles.allElementsBoundByIndex.contains(where: \.isHittable), "The nickname is the only call title.")
            let microphone = app.buttons["chat.call.microphone"]
            let speaker = app.buttons["chat.call.speaker"]
            try expect(microphone, "Microphone control")
            try expect(speaker, "Speaker control")
            XCTAssertEqual(microphone.value as? String, "Off")
            let current = try XCTUnwrap(speaker.value as? String)
            XCTAssertTrue(["Off", "On"].contains(current))
            try tap(speaker, "Change the output preference")
            try waitUntil("Speaker preference to change") {
                speaker.value as? String == (current == "Off" ? "On" : "Off")
            }
            XCTAssertEqual(microphone.value as? String, "Off")
            if mode == "voice" {
                XCUIDevice.shared.press(.home)
                try waitUntil("Backgrounded preview") {
                    self.app.state == .runningBackground || self.app.state == .runningBackgroundSuspended
                }
                app.activate()
                try waitUntil("Resumed preview controls", timeout: 15) {
                    microphone.exists && microphone.isEnabled && microphone.isHittable
                }
                XCTAssertEqual(microphone.value as? String, "Off")
            }
            try tap(app.buttons["chat.call.end"], "End the call")
            try expect(toggle, "Return to the same conversation")
            XCTAssertFalse(entry.exists)
            XCTAssertEqual(draft.value as? String, draftText)
            XCTAssertTrue(app.buttons["Send message"].isEnabled)
        }
    }

    @MainActor
    func testChatMicrophoneDenial() throws {
        guard ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] == "Gigi QA" else {
            throw XCTSkip("Microphone permission testing requires the dedicated Gigi QA simulator.")
        }
        app.resetAuthorizationStatus(for: .microphone)
        addTeardownBlock { @MainActor in self.app.resetAuthorizationStatus(for: .microphone) }
        try openStudioChat()
        let voice = app.buttons["chat.call.voice"]
        let toggle = app.buttons["chat.actions.toggle"]
        try tap(toggle, "Open composer actions")
        try expect(voice, "Voice preview action")
        try tap(voice, "Open the local voice preview")
        let microphone = app.buttons["chat.call.microphone"]
        try expect(microphone, "Muted microphone")
        XCTAssertEqual(microphone.value as? String, "Off")
        try tap(microphone, "Request microphone access")
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let microphoneTitle = NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS %@ OR label CONTAINS %@",
                                          "microphone", "\u{9ea6}\u{514b}\u{98ce}", "\u{9ea5}\u{514b}\u{98a8}")
        let denied = NSPredicate(format: "label IN %@",
                                 ["Don’t Allow", "Don't Allow", "\u{4e0d}\u{5141}\u{8bb8}", "\u{4e0d}\u{5141}\u{8a31}"])
        let deny = system.alerts.containing(microphoneTitle).buttons.matching(denied).firstMatch
        try tap(deny, "Deny the system microphone permission")
        let notice = app.alerts["Something went wrong"]
        try expect(notice.staticTexts["Allow microphone access in Settings to use the microphone."], "Microphone recovery alert")
        attach("ChatMicrophoneDenied")
        try tap(notice.buttons["OK"], "Dismiss microphone recovery")
        XCTAssertEqual(microphone.value as? String, "Off")
        try tap(app.buttons["chat.call.end"], "Leave the preview with the microphone denied")
        try expect(toggle, "Return to Blair’s conversation")
        try expect(app.buttons["Record a voice message"], "Restored chat composer")
    }

    @MainActor private func cancelChatPhotoPicker() throws {
        let cancelLabels = ["Cancel", "Close", "Dismiss", "\u{53d6}\u{6d88}", "\u{5173}\u{95ed}", "\u{95dc}\u{9589}"]
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", cancelLabels)).firstMatch
        try tap(cancel, "Cancel the system photo picker")
    }

    @MainActor private func openStudioChat() throws {
        try startStudioSession()
        let inbox = app.buttons["Messages"]
        let conversation = app.buttons["Message Blair Ellis"]
        try tap(inbox, "Open the inbox")
        if !conversation.waitForExistence(timeout: 2) {
            DevicePrompts.dismissPasswordSave(in: app)
            try tap(inbox, "Open the inbox after the password prompt")
        }
        try tap(conversation, "Open Blair’s conversation")
    }

    @MainActor private func dismissCameraPrompts() throws {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let camera = NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS %@ OR label CONTAINS %@",
                                 "camera", "\u{76f8}\u{673a}", "\u{76f8}\u{6a5f}")
        let permission = system.alerts.containing(camera).firstMatch
        if permission.waitForExistence(timeout: 2) {
            let allow = permission.buttons.matching(NSPredicate(format: "label IN %@",
                ["Allow", "OK", "\u{5141}\u{8bb8}", "\u{5141}\u{8a31}", "\u{597d}"])).firstMatch
            try tap(allow, "Allow camera access for the local video preview")
        }
        let notice = app.alerts["Something went wrong"]
        if AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) == nil {
            try expect(notice.staticTexts.matching(camera).firstMatch, "Missing-camera alert")
            attach("ChatCameraUnavailable")
            try tap(notice.buttons["OK"], "Dismiss camera recovery")
            let unavailable = app.descendants(matching: .any).matching(identifier: "Camera unavailable").firstMatch
            let settings = app.buttons["Open camera settings"]
            try waitUntil("Camera recovery control") { unavailable.exists || settings.exists }
        } else if notice.waitForExistence(timeout: 2) {
            try expect(notice.staticTexts.matching(camera).firstMatch, "Camera recovery message")
            try tap(notice.buttons["OK"], "Dismiss camera recovery")
        }
    }

    @MainActor
    func testInteractiveClipPaging() throws {
        try startStudioSession()
        try tap(app.buttons["Clips"], "Open clips")
        try tap(app.buttons["All"], "Chronological clips")
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "clip.card."))
        try expect(cards.element(boundBy: 2), "Three adjacent clips")
        let gift = app.buttons["Send a gift"]
        XCTAssertFalse(gift.exists, "The clip grid must not offer gifts.")
        let captions = (0..<3).map { index in
            cards.element(boundBy: index).label.replacingOccurrences(of: "Watch clip: ", with: "")
                .components(separatedBy: ", ").dropLast().joined(separator: ", ")
        }
        let surface = app.buttons["player.surface"]
        func check(_ caption: String) throws {
            try waitUntil("Settled on " + caption, timeout: 12) { surface.value as? String == caption }
        }
        func drag(from: CGFloat, to: CGFloat, speed: CGFloat, hold: TimeInterval) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: from))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: to))
            start.press(forDuration: 0.06, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: speed),
                        thenHoldForDuration: hold)
        }

        try tap(cards.firstMatch, "Play the first clip")
        try check(captions[0])
        let elapsed = app.staticTexts["player.elapsed"]
        try waitUntil("Playback to start", timeout: 25) { elapsed.exists && elapsed.label != "0:00" }
        try tap(app.buttons["player.toggle"], "Pause the first clip")
        let pausedAt = elapsed.label
        let mutedFirstClip = app.buttons["Mute"].exists
        if mutedFirstClip { try tap(app.buttons["Mute"], "Mute an audible clip before paging") }
        attach("SwipeStart")
        drag(from: 0.64, to: 0.54, speed: 180, hold: 0.4)
        try check(captions[0])
        XCTAssertEqual(elapsed.label, pausedAt)
        XCTAssertEqual(app.buttons["player.toggle"].label, "Play")
        drag(from: 0.68, to: 0.24, speed: 210, hold: 0.5)
        try check(captions[1])
        attach("SwipeEnd")
        try waitUntil("Incoming video to play", timeout: 25) { elapsed.exists && elapsed.label != "0:00" }
        if mutedFirstClip { XCTAssertFalse(app.buttons["Mute"].exists, "Audible clips should retain the mute preference.") }

        drag(from: 0.30, to: 0.77, speed: 450, hold: 0)
        try check(captions[0])
        drag(from: 0.67, to: 0.27, speed: 850, hold: 0)
        drag(from: 0.67, to: 0.27, speed: 850, hold: 0)
        try check(captions[2])
        drag(from: 0.30, to: 0.77, speed: 520, hold: 0)
        try check(captions[1])
        try tap(app.buttons["player.details"], "Open the current work")
        try expect(app.staticTexts["Discussion"], "Work discussion")
        XCTAssertFalse(gift.exists, "Clip details must not offer gifts.")
        try back()
        try check(captions[1])
        try tap(app.buttons["player.comments"], "Open the current clip discussion")
        try expect(app.staticTexts["Comments"], "Current discussion")
        XCTAssertFalse(gift.exists, "Clip discussions must not offer gifts.")
        try tap(app.buttons["Close"], "Return from discussion")
        try check(captions[1])
        drag(from: 0.30, to: 0.77, speed: 520, hold: 0)
        try check(captions[0])
        drag(from: 0.30, to: 0.77, speed: 520, hold: 0)
        try waitUntil("Wrap to the last clip") {
            guard let caption = surface.value as? String else { return false }
            return !captions.contains(caption)
        }
        drag(from: 0.67, to: 0.27, speed: 520, hold: 0)
        try check(captions[0])
        try tap(app.buttons["Close player"], "Return to clips")
        try expect(cards.firstMatch, "Original clip grid")
        let editorialClip = app.buttons["clip.card.43000000-0000-4000-8000-000000000001"]
        try revealAndTap(editorialClip, "Play Gigi Studio’s published Footwork Exchange")
        try check("Footwork Exchange")
        try expect(app.buttons["player.comments"], "Visible clip controls")
        try waitUntil("Footwork video frames are playing", timeout: 25) { elapsed.exists && elapsed.label != "0:00" }
        XCTAssertFalse(app.buttons["Mute"].exists)
        XCTAssertFalse(app.buttons["Unmute"].exists)
        XCTAssertFalse(gift.exists, "Another creator’s published clip must not offer gifts.")
        try tap(app.buttons["player.report"], "Open clip reporting")
        try expect(app.staticTexts["Report Work"], "Report sheet for the current clip")
        try tap(app.buttons["Cancel"], "Dismiss without reporting")
        try check("Footwork Exchange")
    }

    @MainActor
    func testCommunityPortraitsAcrossTabs() throws {
        try startStudioSession()
        try capturePage("PortraitHome")
        let author = app.buttons["clip.author.5e9c4a4d-6cb6-5c45-95ed-9980b7ecc163"]
        try reveal(author, "Aria’s tutorial credit on Home")
        XCTAssertEqual(author.label, "View Aria Vale profile")
        try capturePage("PortraitHomeTutorial")

        try tap(app.buttons["Clips"], "Open short videos")
        try tap(app.buttons["All"], "Show all clips")
        let blairClip = app.buttons["clip.author.2dedef03-a505-5242-beb7-37837b213086"]
        try reveal(blairClip, "Blair’s clip portrait")
        XCTAssertEqual(blairClip.label, "View Blair Ellis profile")
        try capturePage("PortraitClips")

        try tap(app.buttons["Messages"], "Open conversations")
        let blairContact = app.buttons["Message Blair Ellis"]
        try expect(blairContact, "Blair in recent contacts")
        try expect(app.buttons["View Blair Ellis profile"], "Blair’s conversation row portrait")
        try capturePage("PortraitInbox")
        try tap(blairContact, "Open the existing Blair Ellis conversation")
        try expect(app.staticTexts["I saved your studio loop. Was the lift on seven?"], "Blair’s conversation")
        try capturePage("PortraitChat")
        try back()

        try tap(app.buttons["Home"], "Return to dancer search")
        let search = app.buttons["home.search"]
        try revealAndTap(search, "Open dancer search")
        let field = app.textFields["Search dancers, clips, and challenges"]
        try enter("\n", into: field, name: "Show the full dancer directory")
        let names = ["Aria Vale", "Blair Ellis", "Cleo Lane", "Eden Hart", "Gigi Studio",
                     "Isla Reed", "Jules Avery", "Nora Wynn", "Tess Monroe"]
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "search.dancer."))
        var portraits: [String: [UInt8]] = [:]
        func capturePortrait(_ row: XCUIElement, named name: String) throws {
            try reveal(row, "Directory portrait for " + name)
            let viewport = CGRect(x: 0, y: 75, width: app.frame.width,
                                  height: app.buttons["Home"].frame.minY - 80)
            for _ in 0..<5 where !viewport.contains(row.frame) {
                let dragDown = row.frame.minY < viewport.minY
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.52))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: dragDown ? 0.71 : 0.33))
                start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            }
            XCTAssertTrue(viewport.contains(row.frame), "The full directory portrait should be above the tab bar.")
            let image = try XCTUnwrap(row.screenshot().image.cgImage)
            let side = CGFloat(image.height)
            let portrait = try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 0, width: side, height: side)))
            let center = try XCTUnwrap(portrait.cropping(to: CGRect(x: side / 4, y: side / 4, width: side / 2, height: side / 2)))
            var samples = [UInt8](repeating: 0, count: 64)
            try samples.withUnsafeMutableBytes { buffer in
                let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: 8, height: 8,
                                                     bitsPerComponent: 8, bytesPerRow: 8,
                                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                context.interpolationQuality = .high
                context.draw(center, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            }
            for (other, otherSamples) in portraits {
                let difference = zip(samples, otherSamples).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
                XCTAssertGreaterThan(difference / samples.count, 8, "The portraits for \(name) and \(other) look identical.")
            }
            portraits[name] = samples
            let attachment = XCTAttachment(image: UIImage(cgImage: portrait))
            attachment.name = "DirectoryPortrait-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        for name in names {
            let row = rows.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
            try capturePortrait(row, named: name)
        }
        let environment = ProcessInfo.processInfo.environment
        if let member = environment["GIGI_PORTRAIT_REVIEW_MEMBER_ID"] ?? environment["TEST_RUNNER_GIGI_PORTRAIT_REVIEW_MEMBER_ID"] {
            try capturePortrait(app.buttons["search.dancer." + member], named: "Member")
        }
    }

    @MainActor
    func testStudioPublisherProfile() throws {
        try startStudioSession()
        try tap(app.buttons["home.search"], "Search for the publisher")
        let search = app.textFields["Search dancers, clips, and challenges"]
        try enter("@gigi_studio", into: search, name: "Displayed publisher handle")
        let publisher = app.buttons["search.dancer.41000000-0000-4000-8000-000000000001"]
        try tap(publisher, "Open the Gigi Studio profile")
        try expect(app.staticTexts["@gigi_studio"], "Publisher handle")
        try expect(app.staticTexts["Gigi Studio"], "Publisher name")
        try expect(app.buttons["Videos"], "Publisher video collection")
        XCTAssertFalse(app.buttons["Message"].exists, "An editorial publisher cannot receive a private message.")
        try capturePage("StudioPublisherProfile")

        let actions = app.buttons["More actions"]
        try tap(actions, "Open publisher actions")
        let block = app.buttons["Block"]
        let report = app.buttons["Report"]
        let close = app.buttons["Close"]
        try expect(block, "Block card")
        try expect(report, "Report card")
        try expect(close, "Close publisher actions")
        XCTAssertLessThan(block.frame.midX, report.frame.midX)
        XCTAssertGreaterThan(close.frame.minY, report.frame.maxY)
        attach("PublisherSafetyActions")
        try tap(close, "Dismiss publisher actions")
        try tap(actions, "Reopen publisher actions")
        try tap(block, "Open block confirmation")
        let confirmation = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Block Gigi Studio?")).firstMatch
        try expect(confirmation, "Block confirmation for the publisher")
        try expect(block, "Destructive block action awaiting confirmation")
        attach("PublisherBlockConfirmation")
        if app.buttons["Cancel"].exists {
            try tap(app.buttons["Cancel"], "Cancel blocking the publisher")
        } else {
            let backdrop = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            XCTAssertFalse(block.frame.contains(backdrop.screenPoint))
            backdrop.tap()
        }
        try waitUntil("Block confirmation dismissed") { !confirmation.exists }
        try tap(actions, "Reopen actions after cancelling")
        try tap(report, "Open publisher report reasons")
        for reason in ["Sexual Content", "Abusive Language", "Religious Discrimination", "Incorrect Content", "Gender Discrimination"] {
            try expect(app.buttons[reason], "Publisher report reason " + reason)
        }
        attach("PublisherReportReasons")
        try tap(close, "Dismiss without reporting the publisher")
        try expect(app.staticTexts["@gigi_studio"], "Publisher profile after cancelling the report")

        let videoAuthor = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "clip.author.")).firstMatch
        try reveal(videoAuthor, "Author avatar on the publisher’s video")
        XCTAssertEqual(videoAuthor.label, "View Gigi Studio profile")
    }

    @MainActor
    func testStudioProfileDisplayEdges() throws {
        try startStudioSession()
        let profile = app.buttons["Profile"]
        try tap(profile, "Open own profile")
        if !app.buttons["Settings"].waitForExistence(timeout: 2) {
            DevicePrompts.dismissPasswordSave(in: app)
            try tap(profile, "Open profile after the password prompt")
        }
        try expect(app.staticTexts["@aria.vale"], "Preview account identity")
        let blockedAccounts = app.buttons["Blocked Accounts"]
        let language = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Language")).firstMatch
        XCTAssertFalse(blockedAccounts.exists)
        XCTAssertFalse(language.exists)
        let checkIn = app.buttons["Daily check-in"]
        let videos = app.buttons["Videos"]
        try expect(walletShortcut, "Wallet card")
        try expect(checkIn, "Check-in card")
        let walletFrame = walletShortcut.frame
        let checkInFrame = checkIn.frame
        XCTAssertEqual(walletFrame.minY, checkInFrame.minY, accuracy: 1, "Both shortcuts should start on the same row.")
        XCTAssertEqual(walletFrame.width, checkInFrame.width, accuracy: 1, "The shortcuts should have equal widths.")
        XCTAssertEqual(walletFrame.height, checkInFrame.height, accuracy: 1, "The shortcuts should have equal heights.")
        XCTAssertLessThanOrEqual(walletFrame.maxX, checkInFrame.minX, "Wallet should sit to the left of Check-in.")
        XCTAssertFalse(app.buttons["Backpack"].exists)
        try expect(videos, "Profile video collection")
        let gap = videos.frame.minY - max(walletFrame.maxY, checkInFrame.maxY)
        XCTAssertGreaterThanOrEqual(gap, 0)
        XCTAssertLessThan(gap, 44, "The collection tabs should follow the cards without an empty row.")
        try capturePage("StudioProfile")
        try verifyArtworkEdge(atBottom: false, minimumBrightness: 12)
        try tap(app.buttons["Settings"], "Open profile settings")
        try expect(blockedAccounts, "Blocked accounts in Settings")
        try expect(language, "Language in Settings")
        try back()
        try revealAndTap(walletShortcut, "Open the wallet shortcut")
        try expect(app.buttons["wallet.pack.400"], "Wallet coin packs")
        try back()
        try revealAndTap(checkIn, "Open the check-in shortcut")
        try expect(app.navigationBars["Daily Check-In"], "Check-in calendar")
        try back()
    }

    @MainActor
    func testClipCoverControls() throws {
        try startStudioSession()
        try tap(app.buttons["Clips"], "Open short videos")
        for filter in ["All", "Popular"] {
            try checkClipCover(filter: filter)
        }
    }

    @MainActor
    func testSettingsAccountActions() throws {
        try startStudioSession()
        let profile = app.buttons["Profile"]
        let settings = app.buttons["Settings"]
        try tap(profile, "Open own profile")
        if !settings.waitForExistence(timeout: 2) {
            DevicePrompts.dismissPasswordSave(in: app)
            try tap(profile, "Open profile after the password prompt")
        }
        try tap(settings, "Open settings")
        let notifications = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Notifications")).firstMatch
        let delete = app.buttons["Delete Account"]
        let logout = app.buttons["Log Out"]
        try expect(notifications, "Last preference row")
        try expect(delete, "Account deletion action")
        try expect(logout, "Sign-out action")
        let lastRow = notifications.frame
        XCTAssertEqual(logout.frame.minY - lastRow.maxY, 24, accuracy: 1)
        XCTAssertEqual(delete.frame.minY - logout.frame.maxY, 10, accuracy: 1)
        for button in [logout, delete] {
            XCTAssertTrue(button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertLessThan(button.frame.width, lastRow.width * 0.85)
            XCTAssertEqual(button.frame.midX, lastRow.midX, accuracy: 1)
        }
        try capturePage("SettingsAccountActions")

        for (button, title) in [(logout, "Log out of Gigi?"), (delete, "Delete your account?")] {
            try tap(button, "Open " + title)
            let alert = app.alerts[title]
            try expect(alert, "Account confirmation")
            try tap(alert.buttons["Cancel"], "Cancel the account action")
            try waitUntil("Return to settings") { !alert.exists && notifications.isHittable }
        }
    }

    @MainActor private func checkClipCover(filter: String) throws {
        let selector = app.buttons[filter]
        try revealAndTap(selector, "Show " + filter + " clips")
        let avatar: XCUIElement
        let knownClip = "2dedef03-a505-5242-beb7-37837b213086"
        if filter == "All" {
            avatar = app.buttons["clip.author." + knownClip]
        } else {
            avatar = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "clip.author.")).firstMatch
        }
        try reveal(avatar, "Clip author in " + filter)
        let id = String(avatar.identifier.dropFirst("clip.author.".count))
        let cover = app.buttons["clip.card." + id]
        let name = String(avatar.label.dropFirst("View ".count).dropLast(" profile".count))
        let caption = cover.label.replacingOccurrences(of: "Watch clip: ", with: "")
            .components(separatedBy: ", ").dropLast().joined(separator: ", ")
        if filter == "All" {
            XCTAssertEqual(name, "Blair Ellis")
            XCTAssertEqual(caption, "Float the last count")
            let more = app.buttons["clip.more." + id]
            try expect(more, "More button on the creator’s clip")
            attach("ClipCover")
            try tap(more, "Open the clip's cover menu")
            try expect(app.buttons["Report Clip"], "Report this clip")
            try expect(app.buttons["Block Dancer"], "Block this creator")
            attach("ClipCoverActions")
            try tap(app.buttons["Close"], "Dismiss the cover menu")
        }
        XCTAssertGreaterThanOrEqual(avatar.frame.width, 44)
        XCTAssertGreaterThanOrEqual(avatar.frame.height, 44)
        avatar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        try expect(app.staticTexts[name], "Selected creator profile")
        if filter == "All" { try expect(app.staticTexts["@blair.ellis"], "Matching clip creator") }
        XCTAssertFalse(app.buttons["player.surface"].exists)
        try tap(app.buttons["Back"].firstMatch, "Return directly from the creator to " + filter)
        try expect(cover, "Restored clip grid")
        XCTAssertTrue(selector.isSelected)

        try reveal(cover, "Video cover")
        cover.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let surface = app.buttons["player.surface"]
        try waitUntil("Playback of " + caption, timeout: 15) { surface.value as? String == caption }
        try tap(app.buttons["Close player"], "Return to the clip grid")
        try expect(avatar, "Restored author button")
        XCTAssertTrue(selector.isSelected)
    }

    @MainActor
    func testFullscreenSecondaryRoutes() throws {
        try startStudioSession()
        try tap(app.buttons["Profile"], "Open own profile")
        try revealAndTap(app.buttons["Edit"], "Open profile editor")
        try expect(app.navigationBars["Edit Profile"], "Profile editor")
        try capturePage("EdgeEditor")
        try back()

        let followers = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Followers")).firstMatch
        try revealAndTap(followers, "Followers")
        try expect(app.navigationBars["Followers"], "Followers list")
        try capturePage("EdgeFollowers")
        try back()
        try revealAndTap(app.buttons["Settings"], "Open settings")
        try expect(app.buttons["Delete Account"], "Account settings")
        try capturePage("EdgeSettings")
        for title in ["Blocked Accounts", "Language"] {
            let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            try tap(item, title)
            try expect(app.navigationBars[title], title)
            try capturePage(title)
            try back()
        }
        try back()
        try revealAndTap(app.buttons["Daily check-in"], "Open check-in")
        try expect(app.navigationBars["Daily Check-In"], "Check-in calendar")
        try capturePage("EdgeCheckIn")
        try back()
        let wallet = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "My Wallet")).firstMatch
        try revealAndTap(wallet, "Open wallet")
        try expect(app.buttons["wallet.pack.400"], "Coin grid")
        try capturePage("EdgeWallet")
        try tap(app.buttons["Activity"], "Open activity")
        try expect(app.navigationBars["Recent Coin Activity"], "Wallet activity")
        try capturePage("EdgeActivity")
        try tap(app.buttons["Done"], "Close activity")
        try back()

        try tap(app.buttons["Home"], "Home")
        try tap(app.buttons["View Blair Ellis"], "Open creator profile")
        try tap(app.buttons["More actions"], "Creator actions")
        try expect(app.buttons["Block"], "Creator block card")
        try expect(app.buttons["Report"], "Creator report card")
        attach("EdgeProfileActions")
        try tap(app.buttons["Report"], "Read report categories")
        try expect(app.staticTexts["Report Type"], "Report categories")
        attach("EdgeReport")
        try tap(app.buttons["Close"], "Close without reporting")
        try tap(app.buttons["Back"].firstMatch, "Return to Home")
        try revealAndTap(app.buttons["Play Bounce from the shoulders"], "Open a landscape tutorial")
        let elapsed = app.staticTexts["player.elapsed"]
        try expect(elapsed, "Landscape player")
        try waitUntil("Landscape video to advance", timeout: 25) {
            elapsed.exists && !elapsed.label.isEmpty && elapsed.label != "0:00"
        }
        try tap(app.buttons["player.toggle"], "Pause the landscape performance")
        try capturePage("EdgeLandscape")
        try tap(app.buttons["Aria Vale"], "Open creator card")
        try expect(app.buttons["View Profile"], "Creator card")
        try capturePage("EdgeCreatorCard")
        try tap(app.buttons["Close"], "Close creator card")
        try tap(app.buttons["player.details"], "Open work details")
        try expect(app.staticTexts["Discussion"], "Work discussion")
        try capturePage("EdgeWork")
        try back()
        try tap(app.buttons["Close player"], "Close landscape player")
        try tap(app.buttons["Profile"], "Return to profile")
    }

    @MainActor private func signOutStudioForJourney() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["GIGI_STUDIO_PREVIEW_PASSWORD"] != nil || environment["TEST_RUNNER_GIGI_STUDIO_PREVIEW_PASSWORD"] != nil else { return }
        try startStudioSession()
        try tap(app.buttons["Profile"], "Preview profile")
        try expect(app.staticTexts["@aria.vale"], "Studio preview identity")
        try revealAndTap(app.buttons["Settings"], "Open settings")
        try tap(app.buttons["Log Out"], "Switch to the temporary journey account")
        try tap(app.alerts.buttons["Log Out"], "Confirm logout")
        try expect(app.textFields["auth.email"], "Signed-out account entry")
    }

    @MainActor private func startStudioSession() throws {
        let env = ProcessInfo.processInfo.environment
        guard let password = env["GIGI_STUDIO_PREVIEW_PASSWORD"] ?? env["TEST_RUNNER_GIGI_STUDIO_PREVIEW_PASSWORD"] else {
            throw XCTSkip("This walkthrough requires the owner's Gigi Studio preview account.")
        }
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        DevicePrompts.enterWelcome(in: app)
        DevicePrompts.finishExpiredSession(in: app)
        let email = app.textFields["auth.email"]
        if !email.waitForExistence(timeout: 4) {
            let profile = app.buttons["Profile"]
            try expect(profile, "Active session", timeout: 20)
            try waitUntil("Active session to accept input", timeout: 20) {
                if profile.isHittable { return true }
                DevicePrompts.dismissPasswordSave(in: self.app)
                return false
            }
            try tap(profile, "Identify the current simulator session")
            if app.staticTexts["@aria.vale"].waitForExistence(timeout: 5) {
                try tap(app.buttons["Home"], "Return to Home")
            } else {
                try revealAndTap(app.buttons["Settings"], "Open settings to switch preview accounts")
                try revealAndTap(app.buttons["Log Out"], "Switch to the studio account")
                try tap(app.alerts.buttons["Log Out"], "Confirm account switch")
                try expect(email, "Signed-out account entry")
            }
        }
        if email.exists {
            let autoFillWasEnabled = try DevicePrompts.setLabAutoFill(false)
            addTeardownBlock { @MainActor in
                if autoFillWasEnabled { try DevicePrompts.setLabAutoFill(true) }
            }
            app.activate()
            try enter("gigi.studio.aria.vale@example.com", into: email, name: "Studio email")
            try enter(password, into: app.secureTextFields["auth.password"], name: "Studio password")
            try revealAndTap(app.buttons["Accept the Terms of Use and Privacy Policy"], "Agreement consent")
            try revealAndTap(app.buttons["auth.submit"], "Studio sign-in")
        }
        try expect(app.buttons["Create a post"], "Studio home", timeout: 45)
        let recommendation = app.buttons["View Blair Ellis"]
        try expect(recommendation, "Recommended dancer")
        try waitUntil("Studio home to accept input", timeout: 25) {
            if recommendation.isHittable { return true }
            DevicePrompts.dismissPasswordSave(in: self.app)
            return false
        }
    }

    @MainActor private func capturePage(_ name: String) throws {
        var quietSince: TimeInterval?
        try waitUntil("Visible artwork to finish loading", timeout: 28) {
            let loading = self.app.activityIndicators.allElementsBoundByIndex.contains { $0.isHittable }
            if loading { quietSince = nil; return false }
            let now = ProcessInfo.processInfo.systemUptime
            if let quietSince { return now - quietSince >= 1.2 }
            quietSince = now
            return false
        }
        if app.alerts.firstMatch.exists {
            attach(name + "Alert")
            throw JourneyIssue("An unexpected alert interrupted the capture of " + name + ".")
        }
        attach(name)
    }

    @MainActor private func verifyArtworkEdge(atBottom: Bool, minimumBrightness: UInt8) throws {
        let image = try XCTUnwrap(app.screenshot().image.cgImage)
        // Sample a clean strip away from display corners and system glyphs.
        let strip = try XCTUnwrap(image.cropping(to: CGRect(x: image.width / 6, y: atBottom ? image.height - 10 : 2,
                                                           width: image.width / 12, height: 8)))
        var brightness: UInt8 = 0
        try withUnsafeMutableBytes(of: &brightness) { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1,
                                                 bitsPerComponent: 8, bytesPerRow: 1,
                                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
            context.draw(strip, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        XCTAssertGreaterThan(brightness, minimumBrightness, "The artwork must reach the display edge.")
    }

    @MainActor private func launchAccountEntry() throws {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        DevicePrompts.enterWelcome(in: app)
        DevicePrompts.finishExpiredSession(in: app)
        try expect(app.textFields["auth.email"], "Signed-out account entry", timeout: 20)
    }

    @MainActor private func memberJourney(_ account: JourneyAccount, publishingOnly: Bool = false) async throws {
        guard let session = try await account.session() else { throw JourneyIssue("The new account could not be verified.") }
        if !publishingOnly {
            try discoverAndCreate()
            try watchClips()
        }
        try profileAndWallet(accountID: session.user.id)
        try submitRecordedClip()
        try inspectSubmissionAndBalance(accountID: session.user.id)
        try deleteCurrentAccount()
        guard try await account.session() == nil else { throw JourneyIssue("The deleted account could still sign in.") }
    }

    @MainActor private func prepareAccount() async throws -> JourneyAccount {
        continueAfterFailure = false
        let autoFillWasEnabled = try DevicePrompts.setLabAutoFill(false)
        addTeardownBlock { @MainActor in
            if autoFillWasEnabled { try DevicePrompts.setLabAutoFill(true) }
        }
        let account = try JourneyAccount()
        addTeardownBlock {
            let scope = await MainActor.run { (self.registrationStarted, self.deletionAcknowledged) }
            if scope.0 { try await account.cleanup(waitForRegistration: !scope.1) }
        }

        try await account.cleanup(waitForRegistration: false)
        return account
    }

    @MainActor private func welcome() throws {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let welcome = app.buttons["entry.welcome"]
        try expect(welcome, "Welcome screen")
        try verify(welcome.label == "Welcome to Gigi", "The welcome action must name Gigi.")
        try capturePage("Welcome")
        try verifyArtworkEdge(atBottom: false, minimumBrightness: 1)
        try tap(welcome, "Open sign-in")
        try expect(app.textFields["auth.email"], "Email sign-in")
        XCTAssertFalse(app.buttons["Continue with saved account"].exists)
        XCTAssertFalse(app.buttons["Browse without signing in"].exists)
        attach("SignIn")
    }

    @MainActor private func agreementsAndValidation() throws {
        for (title, name) in [("Terms of Use", "TermsOnlinePDF"), ("Privacy Policy", "PrivacyOnlinePDF")] {
            try tap(app.buttons[title], title)
            let online = app.descendants(matching: .any).matching(identifier: "agreement.online").firstMatch
            try expect(online, "Verified online \(title) PDF", timeout: 15)
            try verify(!app.alerts["Saved copy"].exists, "An offline copy appeared during the online PDF check.")
            attach(name)
            try tap(app.buttons["Done"], "Close agreement")
        }
        try tap(app.buttons["auth.submit"], "Submit an empty email")
        try expect(app.alerts.staticTexts["Enter a valid email address."], "Native email validation alert")
        attach("EmailValidationAlert")
        try tap(app.alerts.buttons["OK"], "Dismiss validation")
    }

    @MainActor private func registerAndConfirm(_ account: JourneyAccount) throws {
        try tap(app.buttons["auth.mode.register"], "Registration mode")
        try expect(app.secureTextFields["auth.confirmation"], "Password confirmation")
        attach("Registration")
        try enter(account.email, into: app.textFields["auth.email"], name: "Registration email")
        try enterRegistrationPassword(account.password)
        let consent = app.buttons["Accept the Terms of Use and Privacy Policy"]
        if consent.value as? String != "Checked" {
            try revealAndTap(app.buttons["auth.submit"], "Attempt sign-up before consent")
            try expect(app.alerts.staticTexts["Read and accept the Terms of Use and Privacy Policy to continue."], "Missing sign-up consent")
            try tap(app.alerts.buttons["OK"], "Keep the sign-up form")
            try revealAndTap(consent, "Agreement consent")
        }
        registrationStarted = true
        try revealAndTap(app.buttons["auth.submit"], "Create the temporary account")
        try expect(app.alerts["Account created"], "Server-acknowledged registration", timeout: 45)
        attach("RegistrationAcknowledged")
        try tap(app.alerts.buttons["OK"], "Confirm registration")
        try waitUntil("Return to sign-in") { !self.app.secureTextFields["auth.confirmation"].exists }
        let email = app.textFields["auth.email"]
        try expect(email, "Retained email")
        try verify(email.value as? String == account.email, "The registration email was not retained.")
        let password = app.secureTextFields["auth.password"]
        try expect(password, "Cleared sign-in password")
        let cleared = (password.value as? String) ?? ""
        try verify(cleared.isEmpty || cleared == password.placeholderValue, "The password field was not cleared.")
        try closeStrongPasswordSuggestionIfShown()
        attach("SignInAfterRegistration")
    }

    @MainActor private func enterRegistrationPassword(_ password: String) throws {
        enteringVisibleCredential = true
        try revealAndTap(app.buttons["Show password"], "Show password")
        try revealAndTap(app.buttons["Show confirmation"], "Show confirmation")
        let clipboard = UIPasteboard.general
        clipboard.setItems([["public.utf8-plain-text": password]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(90)])
        let version = clipboard.changeCount
        defer { if clipboard.changeCount == version { clipboard.items = [] } }
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for identifier in ["auth.password", "auth.confirmation"] {
            let field = app.textFields[identifier]
            try revealAndTap(field, "Editable registration field")
            field.press(forDuration: 1.2)
            let paste = app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["Paste", "\u{7c98}\u{8d34}", "\u{8cbc}\u{4e0a}"])).firstMatch
            if paste.waitForExistence(timeout: 2), paste.isHittable {
                paste.tap()
            } else {
                app.typeKey("v", modifierFlags: .command)
            }
            try waitUntil("Paste into the selected registration field") {
                if field.value as? String == password { return true }
                for surface in [self.app, system] {
                    let allow = surface.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow Paste", "\u{5141}\u{8bb8}\u{7c98}\u{8d34}", "\u{5141}\u{8bb8}\u{7c98}\u{8cbc}"])).firstMatch
                    if allow.exists && allow.isHittable { allow.tap(); break }
                }
                return false
            }
        }
        try revealAndTap(app.buttons["Hide confirmation"], "Hide confirmation")
        try revealAndTap(app.buttons["Hide password"], "Hide password")
        try expect(app.secureTextFields["auth.password"], "Secure password field")
        try expect(app.secureTextFields["auth.confirmation"], "Secure confirmation field")
        enteringVisibleCredential = false
    }

    @MainActor private func enterRetainedAccount(_ account: JourneyAccount) throws {
        let password = app.secureTextFields["auth.password"]
        let consent = app.buttons["Accept the Terms of Use and Privacy Policy"]
        try enter(account.password, into: password, name: "Sign-in password")
        try closeStrongPasswordSuggestionIfShown()
        if consent.value as? String == "Unchecked" { try revealAndTap(consent, "Sign-in consent") }
        if app.keyboards.firstMatch.exists {
            try tap(password, "Focus the sign-in password")
            password.typeText("\n")
        } else {
            try revealAndTap(app.buttons["auth.submit"], "Sign in")
        }
        try expect(app.buttons["Create a post"], "Signed-in Home", timeout: 45)
        try waitForHome()
        attach("Home")
    }

    @MainActor private func waitForHome(needsSearch: Bool = true) throws {
        let search = app.buttons["home.search"]
        let messages = app.buttons["Messages"]
        var readySince: TimeInterval?
        try waitUntil("Home controls to become interactive", timeout: 40) {
            let ready = (!needsSearch || (search.exists && search.isHittable)) && messages.exists && messages.isHittable
            if ready {
                let now = ProcessInfo.processInfo.systemUptime
                if let started = readySince { return now - started >= 1.25 }
                readySince = now
            } else {
                readySince = nil
                DevicePrompts.dismissPasswordSave(in: self.app)
            }
            return false
        }
    }

    @MainActor private func closeStrongPasswordSuggestionIfShown() throws {
        // These are system-owned English and Simplified Chinese labels from Password AutoFill.
        let localizedTitle = "\u{4f7f}\u{7528}\u{5f3a}\u{5bc6}\u{7801}"
        let title = NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS %@", "Use Strong Password", localizedTitle)
        let dismissLabels = ["Close", "Cancel", "Use My Own Password", "Choose My Own Password",
                             "\u{5173}\u{95ed}", "\u{53d6}\u{6d88}", "\u{4f7f}\u{7528}\u{6211}\u{81ea}\u{5df1}\u{7684}\u{5bc6}\u{7801}"]
        for host in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            guard host.staticTexts.matching(title).firstMatch.exists else { continue }
            let dismiss = host.buttons.matching(NSPredicate(format: "label IN %@", dismissLabels)).firstMatch
            if dismiss.exists && dismiss.isHittable { dismiss.tap(); return }
        }

        // On Gigi QA the system sometimes draws the sheet outside the app's accessibility tree.
        // Match the sheet title in its observed region before touching the screenshot-verified close glyph.
        guard let snapshot = XCUIScreen.main.screenshot().image.cgImage else { return }
        let recognition = VNRecognizeTextRequest()
        recognition.recognitionLevel = .accurate
        recognition.recognitionLanguages = ["en-US", "zh-Hans"]
        recognition.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: snapshot, options: [:]).perform([recognition])
        let hasSheet = (recognition.results ?? []).contains { observation in
            guard let text = observation.topCandidates(1).first?.string.replacingOccurrences(of: " ", with: "") else { return false }
            let screenY = 1 - observation.boundingBox.midY
            return (0.60...0.86).contains(screenY) &&
                (text.localizedCaseInsensitiveContains("UseStrongPassword") || text.contains(localizedTitle))
        }
        guard hasSheet else { return }
        try verify(abs(app.frame.width / app.frame.height - 345.0 / 750.0) < 0.015,
                   "The system password sheet has an unrecognized layout.")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.912, dy: 0.578)).tap()
    }

    @MainActor private func discoverAndCreate() throws {
        try tap(app.buttons["home.search"], "Open Home search")
        let search = app.textFields["Search dancers, clips, and challenges"]
        try enter("Footwork", into: search, name: "Search query")
        if app.keyboards.buttons["Search"].exists { app.keyboards.buttons["Search"].tap() }
        try expect(app.staticTexts["Challenges"], "Grouped challenge search results")
        attach("HomeSearch")
        try tap(app.buttons["home.search"], "Close Home search")

        let join = app.buttons["Join Now"]
        if join.exists {
            try tap(join, "Open the active challenge invitation")
            try expect(app.buttons["Cancel"], "Challenge cancellation")
            attach("ChallengeInvitation")
            try tap(app.buttons["Cancel"], "Cancel the invitation")
            try expect(app.buttons["Create a post"], "Home after cancellation")
            try tap(join, "Reopen challenge invitation")
            try expect(app.buttons["Cancel"], "Challenge invitation")
            try tap(app.buttons["challenge.confirm"], "Confirm the challenge")
            try expect(app.buttons["Create My Entry"], "Challenge overview")
            attach("ChallengeDetails")
            try tap(app.buttons["Create My Entry"], "Create a challenge entry")
            try expect(app.buttons["Record"], "Challenge entry camera")
            try expect(app.buttons["Remove"], "Attached challenge")
            attach("ChallengeComposer")
            try back()
            try expect(app.buttons["Create My Entry"], "Restored challenge overview")
            try back()
        } else if app.buttons["View Entries"].exists {
            try tap(app.buttons["View Entries"], "Open the latest archived challenge")
            try expect(app.staticTexts["Submissions Closed"], "Entries are archived")
            XCTAssertFalse(app.buttons["Create My Entry"].exists)
            try back()
        } else {
            try expect(app.staticTexts["No open challenge"], "Empty challenge calendar")
        }
        try tap(app.buttons["Create a post"], "Create a regular post")
        try expect(app.buttons["Upload"], "Regular post upload")
        attach("PostComposer")
        try back()
    }

    @MainActor private func watchClips() throws {
        try tap(app.buttons["Clips"], "Clips tab")
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "clip.card."))
        try expect(cards.element(boundBy: 1), "Two approved clips")
        let first = cards.element(boundBy: 0).frame
        let second = cards.element(boundBy: 1).frame
        try verify(abs(first.midY - second.midY) < 10 && second.minX > first.minX,
                   "The first two clip cards are not in separate columns of the same row.")
        attach("ClipsAll")
        try tap(app.buttons["Popular"], "Popular filter")
        attach("ClipsPopular")
        try tap(app.buttons["All"], "All clips")
        try tap(cards.firstMatch, "Watch an approved clip")
        let elapsed = app.staticTexts["player.elapsed"]
        try expect(elapsed, "Player controls", timeout: 15)
        try waitUntil("Advancing video playback", timeout: 9) {
            elapsed.exists && elapsed.label != "0:00" && !elapsed.label.isEmpty
        }
        let toggle = app.buttons["player.toggle"]
        try tap(toggle, "Pause playback")
        try waitUntil("Paused state") { toggle.label == "Play" }
        attach("ClipPlayer")
        try tap(app.buttons["Playback speed"], "Practice playback speed")
        try tap(app.buttons["0.5×"], "Select half speed")
        try tap(app.buttons["Start Loop"], "Mark the start of a practice loop")
        try expect(app.buttons["End Loop"], "Practice loop end control")
        try tap(app.buttons["player.comments"], "Open clip discussion")
        try expect(app.staticTexts["Comments"], "Discussion sheet")
        attach("ClipComments")
        try tap(app.buttons["Close"], "Close discussion")
        try tap(app.buttons["player.details"], "Work details")
        try expect(app.staticTexts["Discussion"], "Shared work discussion")
        attach("WorkDetails")
        try back()
        try expect(app.buttons["Close player"], "Returned player")
        try tap(app.buttons["Close player"], "Return to clip grid")
        try expect(cards.firstMatch, "Restored clip grid")
    }

    @MainActor private func profileAndWallet(accountID: UUID) throws {
        try tap(app.buttons["Messages"], "Messages tab")
        try expect(app.buttons["messages.findDancers"], "New account inbox welcome")
        attach("Messages")
        try tap(app.buttons["Profile"], "Profile tab")
        let expectedHandle = "@dancer_" + accountID.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        try expect(app.staticTexts[expectedHandle], "This run's authenticated profile")
        attach("MyProfile")
        try revealAndTap(app.buttons["Settings"], "Profile settings")
        try expect(app.buttons["Delete Account"], "Account settings")
        attach("Settings")
        try back()
        let wallet = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "My Wallet")).firstMatch
        try revealAndTap(wallet, "Wallet")
        let packs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "wallet.pack."))
        try expect(packs.firstMatch, "Coin pack grid")
        try verify(packs.count == 9, "The wallet must expose nine coin packs.")
        for amount in [400, 800, 2450, 5150, 10800, 16900, 29400, 42900, 63700] {
            try expect(app.buttons["wallet.pack.\(amount)"], "Configured coin quantity")
        }
        try verify(!app.buttons["Continue"].isEnabled, "Checkout requires a selected offer.")
        attach("Wallet")
        try back()
        try revealAndTap(app.buttons["Daily check-in"], "Daily check-in")
        try expect(app.buttons["Claim 10 Coins"], "Day-one claim")
        attach("DailyCheckIn")
        try tap(app.buttons["Claim 10 Coins"], "Claim the daily reward")
        try expect(app.buttons["Claimed"], "Server-acknowledged check-in", timeout: 30)
        attach("DailyCheckInClaimed")
        try back()
        try checkWalletBalance(10)
    }

    @MainActor private func submitRecordedClip() throws {
        try tap(app.buttons["Home"], "Home after check-in")
        try tap(app.buttons["Create a post"], "Compose a recorded clip")
        try tap(app.buttons["Upload"], "Open the system media picker")
        let assetLabel = NSPredicate(format: "label BEGINSWITH[c] %@ OR label CONTAINS[c] %@ OR label CONTAINS %@", "Video,", "7 seconds", "0:07")
        var selectedAsset: XCUIElement?
        var verifiedPoint: CGVector?
        try waitUntil("The dedicated QA library's single dance video", timeout: 24) {
            for query in [self.app.cells, self.app.buttons, self.app.images] {
                let matches = query.matching(assetLabel)
                if matches.count == 1 && matches.firstMatch.isHittable {
                    selectedAsset = matches.firstMatch
                    return true
                }
            }
            let library = self.app.collectionViews.cells
            if library.count == 1 && library.firstMatch.isHittable {
                selectedAsset = library.firstMatch
                return true
            }
            verifiedPoint = self.verifiedFixturePoint()
            return verifiedPoint != nil
        }
        attach("SystemMediaPicker")
        if let selectedAsset {
            try tap(selectedAsset, "Select the prepared dance video")
        } else if let verifiedPoint {
            app.coordinate(withNormalizedOffset: verifiedPoint).tap()
        } else {
            throw JourneyIssue("The prepared QA video was not found.")
        }
        if app.buttons["Add"].isHittable { app.buttons["Add"].tap() }
        let range = app.staticTexts["post.range"]
        try expect(range, "Imported duration", timeout: 30)
        try verify(range.label == "0:00 – 0:07", "The selected clip did not match the seven-second QA footage.")
        let start = app.sliders["Trim start"]
        try reveal(start, "Trim start")
        start.adjust(toNormalizedSliderPosition: 0.24)
        try waitUntil("Updated trim range") { range.label != "0:00 – 0:07" && range.label.hasSuffix("0:07") }
        let cover = app.sliders["Cover frame"]
        try reveal(cover, "Cover selection")
        try waitUntil("Cover editor ready") { cover.isEnabled }
        cover.adjust(toNormalizedSliderPosition: 0.45)
        try waitUntil("Cover frame saved") { cover.isEnabled }
        attach("ClipTrimAndCover")
        let preview = app.buttons["Preview"]
        try revealAndTap(preview, "Preview the trimmed recording")
        try expect(app.staticTexts["Preview"], "Native video preview")
        attach("TrimmedClipPreview")
        try tap(app.buttons["Done"], "Close video preview")
        let caption = app.descendants(matching: .any).matching(identifier: "post.caption").firstMatch
        try enter("QA Footwork Phrase", into: caption, name: "Post caption")
        let done = app.buttons["post.caption.done"]
        if done.waitForExistence(timeout: 2), done.isHittable {
            try tap(done, "Finish editing the caption")
        } else if app.keyboards.buttons["Done"].isHittable {
            app.keyboards.buttons["Done"].tap()
        }
        try verify(caption.value as? String == "QA Footwork Phrase", "The caption changed before submission.")
        let rights = app.switches["post.rights"]
        try reveal(rights, "Media rights confirmation")
        if (rights.value as? String) != "1" {
            rights.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        try waitUntil("Media rights confirmation") { (rights.value as? String) == "1" }
        let unlock = app.buttons["Unlock Posting · 10 Coins"]
        try reveal(unlock, "First-post unlock")
        attach("PopulatedPostComposer")
        try tap(unlock, "Review the first-post charge")
        try expect(app.buttons["Unlock and Submit"], "One-time posting fee confirmation")
        attach("PostingFeeConfirmation")
        try tap(app.buttons["Unlock and Submit"], "Submit the clip for review")
        try expect(app.staticTexts["Submitted for Review"], "Server-acknowledged review submission", timeout: 120)
        attach("SubmittedForReview")
        try tap(app.buttons["Done"], "Close submission receipt")
    }

    @MainActor private func verifiedFixturePoint() -> CGVector? {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return nil }
        let recognition = VNRecognizeTextRequest()
        recognition.recognitionLevel = .accurate
        recognition.minimumTextHeight = 0.007
        recognition.recognitionLanguages = ["en-US", "zh-Hans"]
        recognition.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([recognition])) != nil else { return nil }
        let labels = (recognition.results ?? []).compactMap { observation -> (String, CGRect)? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return (candidate.string.lowercased().replacingOccurrences(of: " ", with: ""), observation.boundingBox)
        }
        let pickerNames = ["photos", "collections", "\u{7167}\u{7247}", "\u{7cbe}\u{9009}\u{96c6}"]
        guard labels.contains(where: { pickerNames.contains($0.0) && $0.1.midY > 0.78 }) else { return nil }
        let timestamps = labels.filter { ["0:07", "00:07", "0\u{ff1a}07"].contains($0.0) && (0.1...0.82).contains($0.1.midY) }
        if timestamps.count == 1 {
            let badge = timestamps[0].1
            return CGVector(dx: badge.midX, dy: 1 - badge.midY)
        }

        // The screenshot-verified first tile on Gigi QA shows the teal dance crew and car.
        // Only select it at this location while the first-use privacy banner is still above the grid.
        let banner = labels.contains { $0.0.contains("privateaccesstophotos") || $0.0.contains("\u{79c1}\u{5bc6}\u{8bbf}\u{95ee}") }
        guard banner, abs(app.frame.width / app.frame.height - 370.0 / 804.0) < 0.015 else { return nil }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        guard let tile = image.cropping(to: CGRect(x: 0.03 * w, y: 0.37 * h, width: 0.23 * w, height: 0.11 * h)) else { return nil }
        var rgba = [UInt8](repeating: 0, count: 4)
        rgba.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.interpolationQuality = .high
            context.draw(tile, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        guard rgba[0] < 33, (48...125).contains(rgba[1]), (46...122).contains(rgba[2]),
              abs(Int(rgba[1]) - Int(rgba[2])) < 27 else { return nil }
        return CGVector(dx: 1.0 / 6.0, dy: 0.43)
    }

    @MainActor private func inspectSubmissionAndBalance(accountID: UUID) throws {
        try tap(app.buttons["Profile"], "Reopen the account profile")
        let expectedHandle = "@dancer_" + accountID.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        try expect(app.staticTexts[expectedHandle], "Current temporary account")
        try revealAndTap(app.buttons["My Posts"], "Open private review statuses")
        let pending = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS[c] %@", "QA Footwork Phrase", "pending")).firstMatch
        try expect(pending, "Uploaded clip pending review", timeout: 15)
        try reveal(pending, "Pending work card")
        attach("MyPostsPendingReview")
        try tap(pending, "Inspect the pending work")
        try expect(app.staticTexts["Pending"], "Review status on the work")
        attach("PendingWorkDetails")
        try back()
        try checkWalletBalance(0)
        try revealAndTap(app.buttons["Settings"], "Settings")
        try expect(app.buttons["Delete Account"], "Account settings")
    }

    @MainActor private var walletShortcut: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "My Wallet")).firstMatch
    }

    @MainActor private func checkWalletBalance(_ amount: Int) throws {
        try waitUntil("Current profile wallet balance") {
            self.walletShortcut.value as? String == "\(amount.formatted()) Coins"
        }
        try revealAndTap(walletShortcut, "Open the account wallet")
        let balance = app.staticTexts["wallet.balance"]
        try expect(balance, "Wallet balance")
        XCTAssertEqual(balance.label, amount.formatted())
        XCTAssertFalse(app.staticTexts["wallet.accountBalance"].exists)
        try back()
    }

    @MainActor private func deleteCurrentAccount() throws {
        try tap(app.buttons["Delete Account"], "Open account deletion")
        let confirm = app.alerts["Delete your account?"]
        try expect(confirm, "Account deletion confirmation")
        attach("DeleteAccountConfirmation")
        try tap(confirm.buttons["Delete Account"], "Delete this run's verified account")
        try expect(app.alerts["Account deleted"], "Server-acknowledged account removal", timeout: 45)
        deletionAcknowledged = true
        attach("AccountDeleted")
        try tap(app.alerts.buttons["OK"], "Dismiss account deletion receipt")
        try expect(app.textFields["auth.email"], "Signed-out account entry")
    }

    @MainActor private func attach(_ name: String) {
        guard !enteringVisibleCredential else { return }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor private func expect(_ element: XCUIElement, _ name: String, timeout: TimeInterval = 8) throws {
        if element.exists { return }
        try verify(element.waitForExistence(timeout: timeout), "\(name) did not appear.")
    }

    @MainActor private func waitUntil(_ name: String, timeout: TimeInterval = 8, _ predicate: @escaping () -> Bool) throws {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in predicate() }, object: nil)
        try verify(XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed, "\(name) did not arrive.")
    }

    @MainActor private func tap(_ element: XCUIElement, _ name: String) throws {
        try expect(element, name)
        if !element.isEnabled || !element.isHittable {
            try waitUntil("\(name) to become available for tapping", timeout: 6) {
                element.exists && element.isEnabled && element.isHittable
            }
        }
        element.tap()
    }

    @MainActor private func reveal(_ element: XCUIElement, _ name: String) throws {
        if element.exists && element.isHittable { return }
        let post = app.scrollViews["post.scroll"]
        let scroll: XCUIElement
        if post.exists && post.frame.height > 100 {
            scroll = post
        } else {
            let viewport = app.frame
            let candidates = app.scrollViews.allElementsBoundByIndex.filter { $0.frame.intersection(viewport).height > 90 }
            guard let largest = candidates.max(by: {
                let a = $0.frame.intersection(viewport), b = $1.frame.intersection(viewport)
                return a.width * a.height < b.width * b.height
            }) else { throw JourneyIssue("The page has no reachable scrolling area for \(name).") }
            scroll = largest
        }
        for _ in 0..<5 {
            if element.exists && element.isHittable { return }
            guard scroll.exists else { break }
            if element.exists && element.frame.midY < scroll.frame.minY + 60 { scroll.swipeDown() }
            else { scroll.swipeUp() }
        }
        if !element.isHittable, scroll.exists {
            for _ in 0..<5 {
                scroll.swipeDown()
                if element.exists && element.isHittable { return }
            }
        }
        try verify(element.exists && element.isHittable, "\(name) could not be reached by scrolling.")
    }

    @MainActor private func revealAndTap(_ element: XCUIElement, _ name: String) throws {
        try reveal(element, name)
        try tap(element, name)
    }

    @MainActor private func enter(_ value: String, into field: XCUIElement, name: String) throws {
        try revealAndTap(field, name)
        field.typeText(value)
    }

    @MainActor private func back() throws {
        let bar = app.navigationBars.firstMatch
        try expect(bar, "Navigation bar")
        let button = bar.buttons["Back"].exists ? bar.buttons["Back"] : bar.buttons.firstMatch
        try tap(button, "Back")
    }

    private func verify(_ condition: Bool, _ message: String) throws {
        guard condition else { throw JourneyIssue(message) }
    }
}

private struct JourneyIssue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private struct JourneyAccount {
    let email: String
    let password: String
    private let publicKey: String
    private let origin = "https://kupmpskbsydgdgadjhvv.supabase.co"

    struct Session: Decodable {
        struct User: Decodable { let id: UUID; let email: String }
        let access_token: String
        let user: User
    }

    init() throws {
        let environment = ProcessInfo.processInfo.environment
        func value(_ name: String) -> String? { environment[name] ?? environment["TEST_RUNNER_" + name] }
        guard let address = value("GIGI_QA_EMAIL"),
              address.range(of: #"^gigi-qa-[0-9a-f]{32}@example\.com$"#, options: .regularExpression) != nil,
              let secret = value("GIGI_QA_PASSWORD"), (12...64).contains(secret.utf8.count),
              let key = value("GIGI_QA_PUBLIC_KEY"), !key.isEmpty else {
            throw JourneyIssue("Provide the run-scoped Gigi QA address, password and public client key to the test runner.")
        }
        email = address
        password = secret
        publicKey = key
    }

    func register() async throws {
        let payload: [String: Any] = ["email": email, "password": password,
                                      "data": ["consent": true, "agreement_revision": "2026-11-27"]]
        let (bytes, status) = try await request(path: "/functions/v1/register-account", body: payload)
        guard status == 201,
              let identity = try JSONSerialization.jsonObject(with: bytes) as? [String: String],
              identity["email"]?.lowercased() == email,
              let id = identity["id"], UUID(uuidString: id) != nil else {
            throw JourneyIssue("The scoped member could not be created through registration (HTTP \(status)).")
        }
    }

    func session() async throws -> Session? {
        let (bytes, status) = try await request(path: "/auth/v1/token?grant_type=password",
                                                body: ["email": email, "password": password])
        if status == 400, let error = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
           (error["error_code"] as? String) == "invalid_credentials" {
            return nil
        }
        guard status == 200 else { throw JourneyIssue("The QA account authentication check returned HTTP \(status).") }
        let session = try JSONDecoder().decode(Session.self, from: bytes)
        guard session.user.email.lowercased() == email else { throw JourneyIssue("The authenticated QA identity did not match this run.") }
        return session
    }

    func cleanup(waitForRegistration: Bool) async throws {
        // A registration request can still finish after an interrupted UI test.
        let attempts = waitForRegistration ? 4 : 1
        for attempt in 0..<attempts {
            if let session = try await session() {
                let (_, status) = try await request(path: "/functions/v1/delete-account", body: ["confirm": true], token: session.access_token)
                guard (200..<300).contains(status) else { throw JourneyIssue("QA self-deletion returned HTTP \(status).") }
                guard try await self.session() == nil else { throw JourneyIssue("QA cleanup could not confirm account removal.") }
                return
            }
            if attempt + 1 < attempts { try await Task.sleep(for: .seconds(4)) }
        }
    }

    private func request(path: String, body: [String: Any], token: String? = nil) async throws -> (Data, Int) {
        guard let url = URL(string: origin + path) else { throw JourneyIssue("The QA service URL is invalid.") }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue(publicKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw JourneyIssue("The QA service returned no HTTP response.") }
        return (data, http.statusCode)
    }
}

extension GigiJourneyTests {
    @MainActor
    func testPracticeFramingAndWorkLinks() throws {
        try startStudioSession()
        try tap(app.buttons["Clips"], "Open Clips")
        let workID = "43000000-0000-4000-8000-000000000001"
        try revealAndTap(app.buttons["clip.card." + workID], "Play Footwork Exchange")
        let toggle = app.buttons["player.toggle"]
        try waitUntil("Official example is playing", timeout: 25) { toggle.exists && toggle.label == "Pause" }
        try tap(toggle, "Pause practice")
        let seek = app.sliders["Playback position"]
        seek.adjust(toNormalizedSliderPosition: 0.94)
        try waitUntil("Footwork example at six seconds") { self.app.staticTexts["player.elapsed"].label == "0:06" }
        XCTAssertFalse(app.buttons["Mute"].exists)
        XCTAssertFalse(app.buttons["Unmute"].exists)
        let frame = try XCTUnwrap(app.screenshot().image.cgImage)
        func meanColor(x: Double, y: Double) throws -> [UInt8] {
            let patch = try XCTUnwrap(frame.cropping(to: CGRect(x: x * Double(frame.width), y: y * Double(frame.height), width: 15, height: 15)))
            var rgba = [UInt8](repeating: 0, count: 4)
            try rgba.withUnsafeMutableBytes { data in
                let context = try XCTUnwrap(CGContext(data: data.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.interpolationQuality = .high
                context.draw(patch, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            return Array(rgba.prefix(3))
        }
        XCTAssertLessThan(try meanColor(x: 0.32, y: 0.25).max() ?? 255, 12, "The area above this landscape frame should be letterboxed.")
        XCTAssertGreaterThan(try meanColor(x: 0.30, y: 0.50).max() ?? 0, 30, "The dancer's source frame should be visible.")
        attach("FullWidthFootworkAtSixSeconds")
        try expect(app.buttons["Share Work"], "Public clip sharing")
        try tap(app.buttons["player.refresh"], "Refresh the clip queue")
        try expect(app.buttons["player.surface"], "Keep the current practice clip")
        XCTAssertEqual(app.buttons["player.surface"].value as? String, "Footwork Exchange")
        let url = try XCTUnwrap(URL(string: "gigi://work/" + workID))
        let shareSheet = app.otherElements["ActivityListView"]
        try tap(app.buttons["Share Work"], "Share from the player footer")
        try expect(shareSheet, "Native sharing from the player")
        let sharedLink = shareSheet.descendants(matching: .any).matching(NSPredicate(format: "label == %@", url.absoluteString)).firstMatch
        try expect(sharedLink, "The player shares the current work")
        let closeShare = shareSheet.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Cancel", "Dismiss"])).firstMatch
        if closeShare.exists && closeShare.isHittable {
            try tap(closeShare, "Dismiss native sharing")
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.14)).tap()
        }
        try waitUntil("Player recovered after native sharing") { !shareSheet.exists }
        XCUIDevice.shared.system.open(url)
        try expect(app.staticTexts["Discussion"], "Open the shared public work", timeout: 25)
        try expect(app.staticTexts["Footwork Exchange"], "The link resolves to its original work")
        let missing = try XCTUnwrap(URL(string: "gigi://work/" + UUID().uuidString.lowercased()))
        XCUIDevice.shared.system.open(missing)
        try expect(app.alerts.staticTexts["This work is unavailable."], "Unavailable shared work", timeout: 25)
        try tap(app.alerts.buttons["OK"], "Dismiss the unavailable link")
        try tap(app.buttons["Work options"], "Open work actions")
        try tap(app.buttons["Share Work"], "Open native sharing")
        try expect(shareSheet, "The native share sheet")
        try expect(shareSheet.descendants(matching: .any).matching(NSPredicate(format: "label == %@", url.absoluteString)).firstMatch,
                   "The share sheet contains the exact public work link")
        try expect(shareSheet.cells.matching(NSPredicate(format: "label == %@", "Copy")).firstMatch, "The share sheet offers Copy")
        attach("NativeApprovedWorkShare")
    }
}

extension GigiJourneyTests {
    @MainActor
    func testLiveChallengeAndCommentReplyControls() throws {
        try startStudioSession()
        let join = app.buttons["Join Now"]
        if join.exists {
            try tap(join, "Inspect the current challenge")
            try tap(app.buttons["challenge.confirm"], "Open the current challenge")
            try expect(app.buttons["Create My Entry"], "Accept entries while the challenge is open")
            try expect(app.staticTexts["Example Routine"], "Scheduled example routine")
        } else {
            try tap(app.buttons["View Entries"], "Open archived entries")
            try expect(app.staticTexts["Submissions Closed"], "Closed challenge state")
            XCTAssertFalse(app.buttons["Create My Entry"].exists)
        }
        attach("ChallengeAvailability")
        let link = try XCTUnwrap(URL(string: "gigi://work/43000000-0000-4000-8000-000000000001"))
        XCUIDevice.shared.system.open(link)
        try expect(app.staticTexts["Discussion"], "Open the editorial work discussion", timeout: 25)
        let reply = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discussion.reply.")).firstMatch
        try revealAndTap(reply, "Select a comment to reply to")
        try expect(app.buttons["Cancel reply"], "Composer targets the selected comment")
        attach("TargetedCommentComposer")
        try tap(app.buttons["Cancel reply"], "Return to a top-level comment")
        XCTAssertFalse(app.buttons["Cancel reply"].exists)
    }
}
