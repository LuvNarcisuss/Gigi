import XCTest
import Vision

@MainActor
enum DevicePrompts {
    // The dedicated test phone enters run-scoped credentials by hand. Password AutoFill is a user setting.
    @discardableResult static func setLabAutoFill(_ enabled: Bool) throws -> Bool {
        guard ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] == "Gigi QA" else { return false }
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        settings.launch()
        defer { settings.terminate() }

        func row(_ labels: [String], swipes: Int = 6) throws {
            let query = settings.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels))
            for n in 0...swipes {
                let item = query.allElementsBoundByIndex.first { $0.isHittable }
                if let item { item.tap(); return }
                if n < swipes { settings.swipeUp() }
            }
            throw NSError(domain: "GigiQA.Device", code: 1, userInfo: [NSLocalizedDescriptionKey:"System setting missing: " + labels[0]])
        }

        if !settings.switches["AutoFillToggle"].exists {
            try row(["General", "\u{901a}\u{7528}", "\u{4e00}\u{822c}"])
            try row(["AutoFill & Passwords", "Autofill & Passwords", "\u{81ea}\u{52a8}\u{586b}\u{5145}\u{4e0e}\u{5bc6}\u{7801}", "\u{81ea}\u{52a8}\u{586b}\u{5145}\u{4e0e}\u{5bc6}\u{7801}\u{7ba1}\u{7406}", "\u{81ea}\u{52d5}\u{586b}\u{5beb}\u{8207}\u{5bc6}\u{78bc}"])
        }
        let toggle = settings.switches["AutoFillToggle"]
        guard toggle.waitForExistence(timeout: 4) else {
            throw NSError(domain:"GigiQA.Device",code:2,userInfo:[NSLocalizedDescriptionKey:"The AutoFill switch was unavailable."])
        }
        let wasEnabled = (toggle.value as? String) == "1"
        if enabled != wasEnabled { toggle.tap() }
        return wasEnabled
    }

    static func dismissPasswordSave(in app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let later = ["\u{4ee5}\u{540e}", "\u{7a0d}\u{540e}", "Not Now", "Later"]
        let actions = NSPredicate(format: "label IN %@", later)
        for surface in [springboard, app] {
            for button in surface.buttons.matching(actions).allElementsBoundByIndex {
                guard let snapshot = try? button.snapshot(), !snapshot.frame.isEmpty else { continue }
                let center = CGPoint(x: snapshot.frame.midX, y: snapshot.frame.midY)
                let screen = springboard.frame
                guard screen.contains(center) else { continue }
                let offset = CGVector(dx: (center.x - screen.minX) / screen.width,
                                      dy: (center.y - screen.minY) / screen.height)
                springboard.coordinate(withNormalizedOffset: offset).tap()
                return
            }
        }
        // A remote Passwords prompt can overlap the app without appearing in either accessibility tree.
        // Locate its title and its non-saving action in the actual display before dismissing it.
        guard let frame = XCUIScreen.main.screenshot().image.cgImage else { return }
        let recognition = VNRecognizeTextRequest()
        recognition.recognitionLanguages = ["en-US", "zh-Hans"]
        recognition.regionOfInterest = CGRect(x: 0.07, y: 0.27, width: 0.86, height: 0.42)
        recognition.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: frame).perform([recognition])) != nil else { return }
        let lines = (recognition.results ?? []).compactMap { observation -> (String, CGRect)? in
            guard let value = observation.topCandidates(1).first?.string else { return nil }
            return (value.replacingOccurrences(of: " ", with: "").lowercased(), observation.boundingBox)
        }
        let titles = ["savepassword", "\u{4fdd}\u{5b58}\u{5bc6}\u{7801}", "\u{50a8}\u{5b58}\u{5bc6}\u{7801}"]
        guard lines.contains(where: { line in titles.contains(where: line.0.contains) }) else { return }
        let labels = later.map { $0.replacingOccurrences(of: " ", with: "").lowercased() }
        guard let action = lines.first(where: { labels.contains($0.0) && $0.1.midX < 0.5 }) else { return }
        springboard.coordinate(withNormalizedOffset: CGVector(dx: action.1.midX, dy: 1 - action.1.midY)).tap()
    }

    static func enterWelcome(in app: XCUIApplication) {
        let welcome = app.buttons["entry.welcome"]
        if welcome.waitForExistence(timeout: 10) { welcome.tap() }
    }

    static func finishExpiredSession(in app: XCUIApplication) {
        let alert = app.alerts.firstMatch
        if alert.waitForExistence(timeout: 1.5), alert.buttons["OK"].exists {
            alert.buttons["OK"].tap()
        }
        let signOut = app.buttons["Sign Out"]
        if signOut.exists && signOut.isHittable { signOut.tap() }
    }
}
