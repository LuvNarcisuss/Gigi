import StoreKitTest
import Vision
import XCTest

@MainActor
final class GigiPurchaseTests: XCTestCase {
    private let app = XCUIApplication()
    private let offers = [(400, "$0.99"), (800, "$1.99"), (2450, "$4.99"), (5150, "$9.99"),
                          (10800, "$19.99"), (16900, "$29.99"), (29400, "$49.99"),
                          (42900, "$69.99"), (63700, "$99.99")]

    // Observe the scheme-launched app without activating a test session or relaunching it.
    func testRunningSchemeCatalog() async throws {
        try requireAcceptance()
        XCTAssertEqual(app.state, .runningForeground)
        try await openWallet(verifyingMember: false)
        try await checkOffers()
        capture("Scheme wallet with all nine prices")
    }

    func testCatalogAndCancellation() async throws {
        try launchWallet()
        try await openWallet(expectedBalance: openingBalance)
        try await checkOffers()
        capture("Wallet showing nine localized prices")
        let original = balance.label
        try selectFirstPack()
        app.alerts["Confirm Purchase"].buttons["Cancel"].tap()
        XCTAssertEqual(balance.label, original)
        try selectFirstPack()
        app.alerts["Confirm Purchase"].buttons["Buy"].tap()
        let dismiss = try await localFirstPackSheet().buttons["dismiss"]
        try await wait(for: dismiss, predicate: "exists == true AND hittable == true")
        dismiss.tap()
        let canceled = app.alerts["Purchase canceled"]
        try await wait(for: canceled, predicate: "exists == true")
        canceled.buttons["OK"].tap()
        XCTAssertEqual(balance.label, original)
    }

    func testSingleCreditAndRelaunch() async throws {
        try launchWallet()
        try await openWallet(expectedBalance: openingBalance)
        try await checkOffers()
        let initial = try XCTUnwrap(Int(balance.label.filter(\.isNumber)))
        try selectFirstPack()
        app.alerts["Confirm Purchase"].buttons["Buy"].tap()
        let buy = try await localFirstPackSheet().buttons["footer"]
        try await wait(for: buy, predicate: "exists == true AND hittable == true")
        buy.tap()
        dismissXcodeSuccess()
        let received = app.alerts["Coins added"]
        try await wait(for: received, predicate: "exists == true")
        received.buttons["OK"].tap()
        XCTAssertEqual(Int(balance.label.filter(\.isNumber)), initial + 400)
        capture("Wallet after verified credit")
        try await openWallet(expectedBalance: initial + 400)
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "GIGI_STOREKIT_TEST")
        app.launch()
        DevicePrompts.enterWelcome(in: app)
        try await openWallet(expectedBalance: initial + 400)
        app.buttons["Activity"].tap()
        try await wait(for: creditRows.firstMatch, predicate: "exists == true")
        capture("Persisted local coin activity")
    }

    // Resume the previously authorized 400-Coin order without making another payment.
    func testRecoverExistingCredit() async throws {
        try requireAcceptance()
        dismissXcodeSuccess()
        try launchWallet()
        dismissCreditNotice()
        try await openWallet()
        if app.buttons["Check Pending Purchases"].exists {
            app.buttons["Check Pending Purchases"].tap()
        }
        dismissCreditNotice()
        try await wait(for: balance, predicate: "label == '400'")
        capture("Verified local 400 Coin balance")
        app.buttons["Activity"].tap()
        try await wait(for: creditRows.firstMatch, predicate: "exists == true")
        XCTAssertEqual(creditRows.count, 1)
        capture("Verified single 400 Coin activity")
        app.terminate()
        app.launchEnvironment["GIGI_STOREKIT_TEST"] = "0"
        app.launch()
        DevicePrompts.enterWelcome(in: app)
        try await openWallet(expectedBalance: 400)
        try await checkOffers()
        capture("Nine prices and balance after relaunch")
    }

    private func dismissXcodeSuccess() {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ok = system.alerts.containing(.staticText, identifier: "You’re all set.").buttons["OK"].firstMatch
        let confirmation = system.alerts.containing(NSPredicate(format: "label CONTAINS[c] 'all set' OR label CONTAINS[c] 'successful'")).buttons["OK"].firstMatch
        if ok.waitForExistence(timeout: 3) { ok.tap() }
        else if confirmation.exists { confirmation.tap() }
        else if system.alerts.staticTexts["[Environment: Xcode]"].exists { system.alerts.buttons["OK"].tap() }
        else { dismissVisibleXcodeSuccess() }
    }

    private func dismissVisibleXcodeSuccess() {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return }
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        request.regionOfInterest = CGRect(x: 0.08, y: 0.20, width: 0.84, height: 0.64)
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil else { return }
        let lines = (request.results ?? []).compactMap { detection -> (String, CGRect)? in
            guard let value = detection.topCandidates(1).first?.string else { return nil }
            return (value.lowercased().filter { $0.isLetter }, detection.boundingBox)
        }
        guard lines.contains(where: { $0.0.contains("environmentxcode") }),
              lines.contains(where: { $0.0.contains("allset") || $0.0.contains("purchasesuccessful") || $0.0.contains("purchasewassuccessful") }),
              let button = lines.first(where: { $0.0 == "ok" }) else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: button.1.midX, dy: 1 - button.1.midY)).tap()
    }

    private func dismissCreditNotice() {
        let ok = app.alerts["Coins added"].buttons["OK"]
        if ok.waitForExistence(timeout: 3) { ok.tap() }
    }

    private var creditRows: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format:
            "identifier BEGINSWITH 'wallet.entry.' AND label CONTAINS 'Coin purchase' AND label CONTAINS '+400'"))
    }

    private var balance: XCUIElement { app.staticTexts["wallet.balance"] }
    private var openingBalance: Int? { configured("GIGI_WALLET_QA_OPENING_BALANCE").flatMap(Int.init) }

    private func configured(_ key: String) -> String? {
        let environment = ProcessInfo.processInfo.environment
        return environment[key] ?? environment["TEST_RUNNER_" + key]
    }

    private func requireAcceptance() throws {
        try XCTSkipUnless(configured("GIGI_WALLET_ACCEPTANCE") == "1" &&
                          ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] == "Gigi QA",
                          "This acceptance requires an authorized local StoreKit run on Gigi QA.")
        continueAfterFailure = false
    }

    private func launchWallet() throws {
        try requireAcceptance()
        let autofill = try DevicePrompts.setLabAutoFill(false)
        addTeardownBlock { @MainActor in if autofill { try DevicePrompts.setLabAutoFill(true) } }
        if let fixture = configured("GIGI_WALLET_STOREKIT_FIXTURE") {
            let data = try XCTUnwrap(Data(base64Encoded: fixture), "Supply the project's local StoreKit fixture.")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("storekit")
            try data.write(to: url, options: .atomic)
            let session = try SKTestSession(contentsOf: url)
            let previous = session.disableDialogs
            session.disableDialogs = false
            addTeardownBlock { @MainActor in
                session.disableDialogs = previous
                try FileManager.default.removeItem(at: url)
            }
        }
        app.launchEnvironment["GIGI_STOREKIT_TEST"] = "1"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        DevicePrompts.enterWelcome(in: app)
    }

    private func openWallet(verifyingMember: Bool = true, expectedBalance: Int? = nil) async throws {
        let member = configured("GIGI_WALLET_QA_ID").flatMap(UUID.init(uuidString:))
        if verifyingMember { _ = try XCTUnwrap(member, "A checkout requires the dedicated QA member's UUID.") }
        DevicePrompts.finishExpiredSession(in: app)
        let email = app.textFields["auth.email"]
        if email.waitForExistence(timeout: 4) {
            let address = try XCTUnwrap(configured("GIGI_WALLET_QA_EMAIL"), "Supply the dedicated member's QA login.")
            let password = try XCTUnwrap(configured("GIGI_WALLET_QA_PASSWORD"))
            try await tapVisible(email)
            email.typeText(address)
            let field = app.secureTextFields["auth.password"]
            try await tapVisible(field)
            field.typeText(password)
            let consent = app.buttons["Accept the Terms of Use and Privacy Policy"]
            if consent.value as? String != "Checked" { try await tapVisible(consent) }
            try await tapVisible(app.buttons["auth.submit"])
            try await wait(for: app.buttons["Create a post"], predicate: "exists == true")
            dismissCreditNotice()
        }
        let walletPage = app.navigationBars["Wallet"]
        if verifyingMember && walletPage.exists { try await tapVisible(walletPage.buttons["Back"]) }
        var profileBalance: Int?
        if verifyingMember || !walletPage.exists {
            let profile = app.buttons["Profile"]
            try await wait(for: profile, predicate: "exists == true")
            let deadline = Date().addingTimeInterval(25)
            var readySince: Date?
            while Date() < deadline {
                if profile.isHittable {
                    if let readySince, Date().timeIntervalSince(readySince) >= 1.5 { break }
                    if readySince == nil { readySince = Date() }
                } else {
                    readySince = nil
                    DevicePrompts.dismissPasswordSave(in: app)
                }
                try await Task.sleep(for: .milliseconds(200))
            }
            try await tapVisible(profile)
            if let member {
                let handle = "@dancer_" + member.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
                try await wait(for: app.staticTexts[handle], predicate: "exists == true")
            }
            let wallet = app.buttons["My Wallet"]
            try await wait(for: wallet, predicate: "exists == true AND value MATCHES '.*[0-9].*'")
            let value = try XCTUnwrap(wallet.value as? String)
            profileBalance = try XCTUnwrap(Int(value.filter(\.isNumber)))
            if let expectedBalance {
                XCTAssertEqual(profileBalance, expectedBalance, "The profile should show the current balance before opening Wallet.")
                capture("Profile wallet balance")
            }
            try await tapVisible(wallet)
        }
        try await wait(for: app.staticTexts["My Coins"], predicate: "exists == true")
        try await wait(for: balance, predicate: "exists == true AND label MATCHES '.*[0-9].*'")
        if let profileBalance { XCTAssertEqual(Int(balance.label.filter(\.isNumber)), profileBalance) }
        XCTAssertFalse(app.staticTexts["wallet.accountBalance"].exists)
        XCTAssertFalse(app.staticTexts["StoreKit Test Coins"].exists)
    }

    private func tapVisible(_ element: XCUIElement) async throws {
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<4 where !element.isHittable && scroll.exists {
            if element.exists && element.frame.midY < scroll.frame.minY + 44 { scroll.swipeDown() }
            else { scroll.swipeUp() }
        }
        try await wait(for: element, predicate: "exists == true AND hittable == true")
        element.tap()
    }

    private func localFirstPackSheet() async throws -> XCUIElement {
        let sheet = XCUIApplication(bundleIdentifier: "com.apple.springboard").otherElements["payment-sheet"]
        try await wait(for: sheet, predicate: "exists == true")
        guard sheet.staticTexts["Xcode"].exists, sheet.staticTexts["$0.99"].exists,
              sheet.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '400 Coins'")).firstMatch.exists else {
            throw NSError(domain: "GigiWalletAcceptance", code: 2, userInfo: [NSLocalizedDescriptionKey: "Expected the local Xcode 400-Coin sheet."])
        }
        return sheet
    }

    private func checkOffers() async throws {
        let first = app.buttons["wallet.pack.400"]
        try await wait(for: first, predicate: "exists == true AND enabled == true")
        for (coins, price) in offers {
            let product = app.buttons["wallet.pack.\(coins)"]
            XCTAssertTrue(product.isEnabled)
            XCTAssertTrue(product.label.contains(price), "Expected \(price) for \(coins) Coins, got \(product.label)")
        }
    }

    private func selectFirstPack() throws {
        app.buttons["wallet.pack.400"].tap()
        app.buttons["Continue"].tap()
        let alert = app.alerts["Confirm Purchase"]
        XCTAssertTrue(alert.waitForExistence(timeout: 8))
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS '$0.99' AND label CONTAINS '400'")).firstMatch.exists)
    }

    private func wait(for element: XCUIElement, predicate: String) async throws {
        let condition = XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)
        let result = await XCTWaiter.fulfillment(of: [condition], timeout: 35)
        if result != .completed {
            if !app.secureTextFields.firstMatch.exists { capture("Wallet failure") }
            XCTFail("Expected \(element) to match \(predicate).")
            throw NSError(domain: "GigiWalletAcceptance", code: 1)
        }
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
