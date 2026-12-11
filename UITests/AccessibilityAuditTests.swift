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

        // Collects every finding on every tab, so one run shows the whole list.
        var findings: [String] = []
        let tabs = ["Today", "To do", "Board", "Ask", "Settings"]
        for tab in tabs {
            open(tab, in: app)
            // iPadOS draws the tab bar, and the audit reports one Dynamic Type finding per tab button
            // there, with no element attached (issue #2: removing a tab removed one per screen).
            // Homebase can't change those, so up to one per tab is allowed; any more still fails.
            var tabBarFindings = 0
            try app.performAccessibilityAudit { issue in
                // WCAG 1.4.3 exempts inactive controls from contrast, such as Ask while the question is empty.
                if issue.auditType == .contrast, let element = issue.element, !element.isEnabled { return true }
                if issue.auditType == .dynamicType, issue.element == nil, tabBarFindings < tabs.count {
                    tabBarFindings += 1
                    return true
                }
                findings.append("\(tab): \(issue.compactDescription) on \(self.describe(issue.element))")
                return true
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    @MainActor
    func testFreshInstallAllowsNoServers() {
        let app = XCUIApplication()
        app.launchArguments = ["-HomebaseUITestMode"]
        app.launch()
        open("Settings", in: app)
        // The line sits below the fold on iPhone, and list rows off screen aren't in the tree yet.
        let line = app.staticTexts["Inglenook may not contact any server right now."]
        var swipes = 0
        while !line.waitForExistence(timeout: 2) && swipes < 5 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(line.exists)
    }

    /// Names the element in a finding. Many have no label, so the type, identifier and position say where it is.
    @MainActor
    private func describe(_ element: XCUIElement?) -> String {
        guard let element else { return "unknown element" }
        let frame = element.frame.integral
        var parts = ["\"\(element.label)\"", "type \(element.elementType.rawValue)"]
        if !element.identifier.isEmpty { parts.append("id \(element.identifier)") }
        parts.append("at \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))")
        return parts.joined(separator: ", ")
    }

    /// iPhone shows a tab bar; iPad shows a floating tab bar or a sidebar, which isn't always a tabBars element.
    @MainActor
    private func open(_ tab: String, in app: XCUIApplication) {
        let inTabBar = app.tabBars.buttons[tab]
        if inTabBar.waitForExistence(timeout: 3) {
            inTabBar.tap()
        } else {
            app.buttons[tab].firstMatch.tap()
        }
    }
}
