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
            try onboarding()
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
    func testRegistrationReturnsToSignIn() async throws {
        let account = try await prepareAccount()
        do {
            try launchAccountEntry()
            try registerAndConfirm(account)
            guard try await account.session() != nil else { throw JourneyIssue("The newly registered account could not authenticate.") }
        } catch {
            attach("RegistrationFailure")
            throw error
        }
    }

    @MainActor
    func testRegisteredMemberJourney() async throws {
        let account = try await prepareAccount()
        do {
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
        try revealAndTap(app.buttons["Backpack"], "Open backpack")
        try expect(app.staticTexts["Available Coins"], "Backpack balance")
        try expect(app.staticTexts["0"], "New account balance")
        try back()
        try revealAndTap(app.buttons["Settings"], "Open settings")
        try revealAndTap(app.buttons["Log Out"], "Log out")
        try tap(app.alerts.buttons["Log Out"], "Confirm logout")
        try expect(app.textFields["auth.email"], "Returned to sign-in")
    }

    @MainActor private func launchAccountEntry() throws {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-gigi.onboarding.v1", "YES"]
        app.launch()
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

    @MainActor private func onboarding() throws {
        let language = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments = language + ["-gigi.onboarding.v1", "NO"]
        app.launch()
        DevicePrompts.finishExpiredSession(in: app)
        for (index, title) in ["Find Your Vibe", "Start Dancing Today", "Connect with Dancers"].enumerated() {
            try expect(app.staticTexts[title], "Onboarding page \(index + 1)")
            attach("Onboarding0\(index + 1)")
            try tap(app.buttons[index < 2 ? "Next" : "Get Started"], "Advance onboarding")
        }

        // Release the argument-domain override before inspecting the normal account entry flow.
        app.terminate()
        app.launchArguments = language
        app.launch()
        if app.buttons["Skip"].waitForExistence(timeout: 2) { app.buttons["Skip"].tap() }
        try expect(app.textFields["auth.email"], "Signed-out account entry", timeout: 18)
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
        try revealAndTap(consent, "Agreement consent")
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
        try waitUntil("Home controls to become interactive", timeout: 16) {
            DevicePrompts.dismissPasswordSave(in: self.app)
            let ready = (!needsSearch || (search.exists && search.isHittable)) && messages.exists && messages.isHittable
            if ready {
                let now = ProcessInfo.processInfo.systemUptime
                if let started = readySince { return now - started >= 1.25 }
                readySince = now
            } else {
                readySince = nil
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
        try tap(join, "Open the active challenge invitation")
        try expect(app.buttons["Cancel"], "Challenge cancellation")
        attach("ChallengeInvitation")
        try tap(app.buttons["Cancel"], "Cancel the invitation")
        try expect(app.buttons["Create a post"], "Home after cancellation")
        try tap(join, "Reopen challenge invitation")
        try expect(app.buttons["Cancel"], "Challenge invitation")
        try tap(app.buttons["Join Now"].firstMatch, "Confirm the challenge")
        try expect(app.buttons["Create My Entry"], "Challenge overview")
        attach("ChallengeDetails")
        try tap(app.buttons["Create My Entry"], "Create a challenge entry")
        try expect(app.buttons["Record"], "Challenge entry camera")
        try expect(app.buttons["Remove"], "Attached challenge")
        attach("ChallengeComposer")
        try back()
        try expect(app.buttons["Create My Entry"], "Restored challenge overview")
        try back()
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
        try expect(app.staticTexts["No conversations yet"], "New account inbox")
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
        let packs = app.buttons.matching(NSPredicate(format: "label == %@", "Coin pack"))
        try expect(packs.firstMatch, "Unconfigured wallet slots")
        try verify(packs.count == 9, "The wallet must expose nine unconfigured slots.")
        for index in 0..<9 {
            try verify(!packs.element(boundBy: index).isEnabled, "An unconfigured wallet slot was enabled.")
        }
        try verify(!app.buttons["Continue"].isEnabled, "Purchase was enabled without a configured coin pack.")
        attach("Wallet")
        try back()
        try revealAndTap(app.buttons["Daily check-in"], "Daily check-in")
        try expect(app.buttons["Claim 10 Coins"], "Day-one claim")
        attach("DailyCheckIn")
        try tap(app.buttons["Claim 10 Coins"], "Claim the daily reward")
        try expect(app.buttons["Claimed"], "Server-acknowledged check-in", timeout: 30)
        attach("DailyCheckInClaimed")
        try back()
        try revealAndTap(app.buttons["Backpack"], "Backpack")
        try expect(app.staticTexts["Available Coins"], "Backpack balance")
        try expect(app.staticTexts["10"], "Claimed coins in the backpack")
        attach("Backpack")
        try back()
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
        try revealAndTap(app.buttons["Backpack"], "Backpack after publishing")
        try expect(app.staticTexts["0"], "Zero balance after the one-time 10-coin charge")
        attach("BackpackAfterPosting")
        try back()
        try revealAndTap(app.buttons["Settings"], "Settings")
        try expect(app.buttons["Delete Account"], "Account settings")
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
