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
        try await openWallet()
        try await checkOffers()
        capture("Scheme wallet with all nine prices")
    }

    func testCatalogAndCancellation() async throws {
        try launchWallet()
        try await openWallet()
        try await checkOffers()
        capture("Wallet showing nine localized prices")
        let original = balance.label
        try selectFirstPack()
        app.alerts["Confirm Purchase"].buttons["Cancel"].tap()
        XCTAssertEqual(balance.label, original)
        try selectFirstPack()
        app.alerts["Confirm Purchase"].buttons["Buy"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let sheet = springboard.otherElements["payment-sheet"]
        let dismiss = sheet.buttons["dismiss"]
        try await wait(for: dismiss, predicate: "exists == true")
        let controls = XCTAttachment(string: sheet.debugDescription)
        controls.name = "Native checkout controls"
        controls.lifetime = .keepAlways
        add(controls)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Native 400 Coins checkout"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        dismiss.tap()
        let canceled = app.alerts["Purchase canceled"]
        try await wait(for: canceled, predicate: "exists == true")
        canceled.buttons["OK"].tap()
        XCTAssertEqual(balance.label, original)
    }

    func testSingleCreditAndRelaunch() async throws {
        try launchWallet()
        try await openWallet()
        try await checkOffers()
        let initial = try XCTUnwrap(Int(balance.label.filter(\.isNumber)))
        let accountBalance = app.staticTexts["wallet.accountBalance"].label
        try selectFirstPack()
        app.alerts["Confirm Purchase"].buttons["Buy"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let sheet = springboard.otherElements["payment-sheet"]
        let buy = sheet.buttons["footer"]
        try await wait(for: sheet, predicate: "exists == true")
        let controls = XCTAttachment(string: sheet.debugDescription)
        controls.name = "Native checkout controls"
        controls.lifetime = .keepAlways
        add(controls)
        XCTAssertTrue(buy.waitForExistence(timeout: 5), sheet.debugDescription)
        XCTAssertTrue(sheet.staticTexts["Xcode"].exists)
        XCTAssertTrue(sheet.staticTexts["$0.99"].exists)
        XCTAssertTrue(sheet.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '400 Coins'")).firstMatch.exists)
        buy.tap()
        dismissXcodeSuccess()
        let received = app.alerts["Coins added"]
        try await wait(for: received, predicate: "exists == true")
        received.buttons["OK"].tap()
        XCTAssertEqual(Int(balance.label.filter(\.isNumber)), initial + 400)
        XCTAssertEqual(app.staticTexts["wallet.accountBalance"].label, accountBalance)
        capture("Local wallet after verified credit")
        app.terminate()
        app.launch()
        DevicePrompts.enterWelcome(in: app)
        try await openWallet()
        XCTAssertEqual(Int(balance.label.filter(\.isNumber)), initial + 400)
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
        let accountBalance = app.staticTexts["wallet.accountBalance"].label
        app.buttons["Activity"].tap()
        try await wait(for: creditRows.firstMatch, predicate: "exists == true")
        XCTAssertEqual(creditRows.count, 1)
        capture("Verified single 400 Coin activity")
        app.terminate()
        app.launchEnvironment["GIGI_STOREKIT_TEST"] = "0"
        app.launch()
        DevicePrompts.enterWelcome(in: app)
        try await openWallet()
        XCTAssertEqual(balance.label, "400")
        XCTAssertEqual(app.staticTexts["wallet.accountBalance"].label, accountBalance)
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

    private func requireAcceptance() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GIGI_WALLET_ACCEPTANCE"] == "1",
                          "This acceptance requires an authorized local StoreKit run on Gigi QA.")
        continueAfterFailure = false
    }

    private func launchWallet() throws {
        try requireAcceptance()
        app.launchEnvironment["GIGI_STOREKIT_TEST"] = "1"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        DevicePrompts.enterWelcome(in: app)
    }

    private func openWallet() async throws {
        let email = app.textFields["auth.email"]
        if email.waitForExistence(timeout: 3) {
            let environment = ProcessInfo.processInfo.environment
            let address = try XCTUnwrap(environment["GIGI_WALLET_QA_EMAIL"], "Use a signed-in QA member or supply its QA login.")
            let password = try XCTUnwrap(environment["GIGI_WALLET_QA_PASSWORD"])
            email.tap()
            email.typeText(address)
            let field = app.secureTextFields["auth.password"]
            field.tap()
            field.typeText(password)
            let consent = app.buttons["Accept the Terms of Use and Privacy Policy"]
            if consent.value as? String != "Checked" { consent.tap() }
            let submit = app.buttons["auth.submit"]
            if !submit.isHittable { app.swipeUp() }
            submit.tap()
            try await wait(for: app.buttons["Profile"], predicate: "exists == true")
            DevicePrompts.dismissPasswordSave(in: app)
            dismissCreditNotice()
        }
        if !app.navigationBars["Wallet"].exists {
            let profile = app.buttons["Profile"]
            try await wait(for: profile, predicate: "exists == true AND hittable == true")
            profile.tap()
            let wallet = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'My Wallet'")).firstMatch
            for _ in 0..<4 where !wallet.isHittable { app.swipeUp() }
            try await wait(for: wallet, predicate: "exists == true AND hittable == true")
            wallet.tap()
        }
        try await wait(for: app.staticTexts["StoreKit Test Coins"], predicate: "exists == true")
        XCTAssertTrue(balance.exists)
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
            capture("Wallet failure")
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
