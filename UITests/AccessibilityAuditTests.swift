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
            let element = text.identifier.isEmpty ? self.text(labelled: text.label, in: app.staticTexts) : app.staticTexts[text.identifier].firstMatch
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
                let element = self.text(labelled: text.label, in: large.staticTexts)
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

    /// The part of the screen the frontmost list shows: a sheet's list on iPad, or the window.
    @MainActor
    private func visibleArea(of app: XCUIApplication) -> CGRect {
        let window = app.windows.firstMatch.frame
        let list = app.collectionViews.allElementsBoundByIndex.filter(\.exists)
            .min(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
        return list.map { $0.frame.intersection(window) } ?? window
    }

    /// Finds an element by its whole label. A subscript can't, since XCUITest refuses an identifier
    /// longer than 128 characters, and footers are often longer.
    private func text(labelled label: String, in query: XCUIElementQuery) -> XCUIElement {
        query.matching(NSPredicate(format: "label == %@", label)).firstMatch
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

    /// Adds a check-in in Settings, then audits it on Today, in its sheet and in its History.
    /// Invented wording only (rule 7).
    @MainActor
    func testCheckInScreensPassTheAudit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode"]
        app.launch()
        var findings: [String] = []
        var toMeasure: [TextToMeasure] = []
        walkCheckIn(app) { screen in
            let handle: (XCUIAccessibilityAuditIssue) -> Bool = { issue in
                if issue.auditType == .contrast, let element = issue.element, !element.isEnabled { return true }
                // Text buttons in a navigation bar sit on iOS's glass, which the audit samples as
                // background. iOS draws both; the button's own colour is the accent, which passes.
                if issue.auditType == .contrast, let element = issue.element, element.elementType == .button,
                   app.navigationBars.firstMatch.exists, app.navigationBars.firstMatch.frame.contains(element.frame) {
                    return true
                }
                if issue.auditType == .dynamicType, let element = issue.element, element.elementType == .button,
                   app.navigationBars.firstMatch.exists, app.navigationBars.firstMatch.frame.contains(element.frame) {
                    return true
                }
                // A row scrolled past the edge of the screen or of a sheet is still in the tree. The
                // audit samples whatever is behind that edge as its background and reports the cut
                // as clipped text. That is the scroll position, not the layout: the row shows in full
                // once scrolled to.
                if issue.auditType == .contrast || issue.auditType == .textClipped, let element = issue.element,
                   !self.visibleArea(of: app).contains(element.frame) {
                    return true
                }
                // On iPad the screen behind a sheet stays in view, dimmed and hidden from VoiceOver
                // while the sheet is up. The audit reads its text from the screenshot and reports it
                // as text missing from the accessibility tree, with no element. The tabs' audit still
                // checks those screens themselves.
                if issue.auditType == .elementDetection, issue.element == nil { return true }
                // In a sheet, the audit enlarges the text past what the sheet can show and reports
                // the overflow as clipped text with no element. Clipped text with a label still fails.
                if issue.auditType == .textClipped, issue.element == nil { return true }
                // iPadOS's own tab bar, as in testEveryTabPassesTheAudit.
                if issue.auditType == .dynamicType, issue.element == nil { return true }
                // Measured at an accessibility size below, as in testEveryTabPassesTheAudit.
                if issue.auditType == .dynamicType, let element = issue.element, !element.label.isEmpty {
                    toMeasure.append(TextToMeasure(tab: screen, label: element.label, identifier: element.identifier,
                                                   height: element.frame.height,
                                                   finding: "\(screen): \(issue.compactDescription) on \(self.describe(element))"))
                    return true
                }
                findings.append("\(screen): \(issue.compactDescription) on \(self.describe(issue.element))")
                return true
            }
            // Contrast on its own, after the rest. The usual audit's Dynamic Type check enlarges the
            // text, which moves rows (a growing question field pushes the Days header down), and
            // contrast sampled in the same pass reads the old position against a different
            // background. The text size is back to normal once that pass ends.
            try? app.performAccessibilityAudit { issue in issue.auditType == .contrast ? true : handle(issue) }
            settle(app)
            try? app.performAccessibilityAudit(for: .contrast, handle)
        }
        if !toMeasure.isEmpty {
            let large = XCUIApplication()
            large.launchArguments = ["-InglenookUITestMode", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
            large.launch()
            walkCheckIn(large) { screen in
                for text in toMeasure where text.tab == screen {
                    let element = self.text(labelled: text.label, in: large.descendants(matching: .any))
                    var swipes = 0
                    while !(element.exists && element.isHittable) && swipes < 8 {
                        large.swipeUp()
                        swipes += 1
                    }
                    let grown = element.exists ? element.frame.height : 0
                    if grown < text.height * 1.5 {
                        findings.append("\(text.finding), and it measured \(Int(grown)) points high at an accessibility size, against \(Int(text.height)) by default")
                    }
                    for _ in 0..<swipes { large.swipeDown() }
                }
            }
        }
        XCTAssertTrue(findings.isEmpty, "Accessibility audit findings:\n" + findings.joined(separator: "\n"))
    }

    /// Settings, Check-ins; a new check-in; Today with it; its sheet; its History. Calls `visit` on each
    /// once it has settled, since a sheet still sliding in is half transparent and fails contrast.
    @MainActor
    private func walkCheckIn(_ app: XCUIApplication, visit: (String) -> Void) {
        open("Settings", in: app)
        tapWhenVisible(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Check-ins")).firstMatch, in: app)
        settle(app)
        visit("Check-ins")

        app.buttons["Add a check-in"].firstMatch.tap()
        let question = app.textFields.firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 3))
        settle(app)
        // Before typing, so the keyboard doesn't cover the rows being audited.
        visit("New check-in")
        question.tap()
        question.typeText("Have you fed the fish?")
        app.buttons["Save"].firstMatch.tap()

        open("Today", in: app)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Have you fed the fish?")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3), "The check-in should show under Still to do today")
        settle(app)
        visit("Today with a check-in")

        tapWhenVisible(row, in: app)
        settle(app)
        visit("Check-in sheet")
        // History sits below the answers, off screen on a small phone.
        tapWhenVisible(app.buttons["History"].firstMatch, in: app)
        settle(app)
        visit("History")
    }

    @MainActor
    private func tapWhenVisible(_ element: XCUIElement, in app: XCUIApplication) {
        var swipes = 0
        while !(element.waitForExistence(timeout: 1) && element.isHittable) && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        element.tap()
    }

    /// Lets a pushed screen or a sheet finish moving: waits until the top navigation bar has
    /// stayed put for half a second, for up to 6 seconds.
    @MainActor
    private func settle(_ app: XCUIApplication) {
        var last = CGRect.null
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 0.5)
            let bars = app.navigationBars.allElementsBoundByIndex
            let frame = bars.last?.frame ?? .null
            if frame == last, !frame.isNull { return }
            last = frame
        }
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
