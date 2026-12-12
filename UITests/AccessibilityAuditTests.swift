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
        app.launchArguments = ["-InglenookUITestMode"]
        app.launch()

        // Collects every finding on every tab, so one run shows the whole list.
        var findings: [String] = []
        var toMeasure: [TextToMeasure] = []
        let tabs = ["Today", "To do", "Board", "Ask", "Settings"]
        for tab in tabs {
            open(tab, in: app)
            // iPadOS draws the tab bar, and the audit reports one Dynamic Type finding per tab button
            // there, with no element attached (issue #2: removing a tab removed one per screen).
            // Inglenook can't change those, so up to one per tab is allowed; any more still fails.
            var tabBarFindings = 0
            try app.performAccessibilityAudit { issue in
                // WCAG 1.4.3 exempts inactive controls from contrast, such as Ask while the question is empty.
                if issue.auditType == .contrast, let element = issue.element, !element.isEnabled { return true }
                if issue.auditType == .dynamicType, issue.element == nil, tabBarFindings < tabs.count {
                    tabBarFindings += 1
                    return true
                }
                // The audit enlarges the text, and a row it saw that is then pushed off screen is
                // reported as not scaling, whether it does or not. Which rows that hits depends on the
                // screen size and how full the list is. So a Dynamic Type finding on named text is
                // measured below instead: it passes only if that text really grows.
                if issue.auditType == .dynamicType, let element = issue.element, !element.label.isEmpty {
                    toMeasure.append(TextToMeasure(tab: tab, label: element.label, identifier: element.identifier,
                                                   height: element.frame.height,
                                                   finding: "\(tab): \(issue.compactDescription) on \(self.describe(element))"))
                    return true
                }
                findings.append("\(tab): \(issue.compactDescription) on \(self.describe(issue.element))")
                return true
            }
        }
        findings += textThatDoesNotGrow(toMeasure)
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Text the audit couldn't follow as it grew, with its height at the default text size.
    private struct TextToMeasure {
        let tab: String
        let label: String
        /// Text that changes, such as the Board's clock, is found again by its identifier instead.
        let identifier: String
        let height: CGFloat
        let finding: String
    }

    /// Relaunches at an accessibility text size and measures each text again. Text that is missing,
    /// or less than one and a half times its default height, keeps the audit's finding.
    @MainActor
    private func textThatDoesNotGrow(_ texts: [TextToMeasure]) -> [String] {
        guard !texts.isEmpty else { return [] }
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        var findings: [String] = []
        for text in texts {
            open(text.tab, in: app)
            let element = app.staticTexts[text.identifier.isEmpty ? text.label : text.identifier].firstMatch
            // The audit doesn't list findings top to bottom, so look down the screen, then back up.
            var swipes = 0
            while !(element.exists && element.isHittable) && swipes < 30 {
                if swipes < 15 { app.swipeUp() } else { app.swipeDown() }
                swipes += 1
            }
            let grown = element.exists ? element.frame.height : 0
            if grown < text.height * 1.5 {
                findings.append("\(text.finding), and it measured \(Int(grown)) points high at an accessibility size, against \(Int(text.height)) by default")
            }
        }
        app.terminate()
        return findings
    }

    /// The screen where calendars shared outside the family are marked. It only shows once
    /// Calendars is on, which needs iOS's permission, so the test allows it when iOS asks.
    @MainActor
    func testSharedOutsideTheFamilyPassesTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode"]
        app.launch()
        try openSharedOutsideTheFamily(in: app)

        var findings: [String] = []
        var toMeasure: [(label: String, height: CGFloat, finding: String)] = []
        try app.performAccessibilityAudit { issue in
            // The same allowances as the tabs: iPadOS's own tab bar, and inactive controls.
            if issue.auditType == .contrast, let element = issue.element, !element.isEnabled { return true }
            if issue.auditType == .dynamicType, issue.element == nil { return true }
            // As on the tabs, a Dynamic Type finding on named text is measured below instead.
            if issue.auditType == .dynamicType, let element = issue.element, !element.label.isEmpty {
                toMeasure.append((element.label, element.frame.height,
                                  "\(issue.compactDescription) on \(self.describe(element))"))
                return true
            }
            findings.append("\(issue.compactDescription) on \(self.describe(issue.element))")
            return true
        }
        app.terminate()

        if !toMeasure.isEmpty {
            let large = XCUIApplication()
            large.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
            large.launch()
            try openSharedOutsideTheFamily(in: large)
            for text in toMeasure {
                let element = large.staticTexts[text.label].firstMatch
                var swipes = 0
                while !(element.exists && element.isHittable) && swipes < 20 {
                    if swipes < 10 { large.swipeUp() } else { large.swipeDown() }
                    swipes += 1
                }
                let grown = element.exists ? element.frame.height : 0
                if grown < text.height * 1.5 {
                    findings.append("\(text.finding), and it measured \(Int(grown)) points high at an accessibility size, against \(Int(text.height)) by default")
                }
            }
            large.terminate()
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Turns Calendars on and opens Shared outside the family, or skips when iOS won't allow it here.
    @MainActor
    private func openSharedOutsideTheFamily(in app: XCUIApplication) throws {
        open("Settings", in: app)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Connections'")).firstMatch, in: app)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calendars'")).firstMatch, in: app)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inglenook may'")).firstMatch, in: app)
        app.buttons["Read only"].firstMatch.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }

        let link = app.buttons["Shared outside the family"].firstMatch
        var swipes = 0
        while !(link.waitForExistence(timeout: 2) && link.isHittable) && swipes < 10 {
            app.swipeUp()
            swipes += 1
        }
        try XCTSkipUnless(link.exists, "Calendars could not be turned on here, so the screen is not shown.")
        link.tap()
        XCTAssertTrue(app.navigationBars["Shared outside the family"].waitForExistence(timeout: 5))
    }

    /// Scrolls to a row if it is below the fold, then taps it.
    @MainActor
    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        var swipes = 0
        while !(element.waitForExistence(timeout: 2) && element.isHittable) && swipes < 5 {
            app.swipeUp()
            swipes += 1
        }
        element.tap()
    }

    @MainActor
    func testFreshInstallAllowsNoServers() {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode"]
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
