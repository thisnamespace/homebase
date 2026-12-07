import XCTest

/// Runs Apple's automated accessibility audit on every tab: the iOS counterpart to the axe checks
/// on the web projects. The app starts in test mode, unlocked with a throwaway key and no disk writes.
final class AccessibilityAuditTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testEveryTabPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-HomebaseUITestMode"]
        app.launch()

        for tab in ["Today", "Ask", "Skills", "Settings"] {
            app.tabBars.buttons[tab].tap()
            try app.performAccessibilityAudit { issue in
                // WCAG 1.4.3 exempts inactive controls from contrast, such as Ask while the question is empty.
                // Every other finding fails the test.
                if issue.auditType == .contrast, let element = issue.element, !element.isEnabled { return true }
                return false
            }
        }
    }

    @MainActor
    func testFreshInstallAllowsNoServers() {
        let app = XCUIApplication()
        app.launchArguments = ["-HomebaseUITestMode"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Homebase may not contact any server right now."].waitForExistence(timeout: 5))
    }
}
