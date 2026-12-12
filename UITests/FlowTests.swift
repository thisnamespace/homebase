import XCTest

/// Walks through what a person does in Inglenook, start to finish, the way Playwright does on the
/// web projects. Each flow is plain code with no brain (AGENTS.md rule 12), and keeps a screenshot
/// of each step in the test report. The app starts in test mode: unlocked with a throwaway key,
/// a fresh vault and no disk writes, so every source starts off.
///
/// Events and reminders go into the simulator's own Calendar and Reminders, and each flow deletes
/// what it added. The names are invented (rule 7).
final class FlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Calendars on, an event added by hand, changed, then deleted with its second tap.
    @MainActor
    func testAddChangeAndDeleteAnEvent() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Calendars are off"].waitForExistence(timeout: 5),
                      "A fresh install reads no calendar until it is turned on.")
        snap("Today with Calendars off")

        turnOn("Calendars", in: app)
        open("Today", in: app)
        let add = app.buttons["Add event"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Calendars could not be set to read and write.")
        add.tap()

        let title = "Dentist \(Int.random(in: 1000...9999))"
        let field = app.textFields["Title"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(title)
        snap("New event form")
        app.buttons["Add"].firstMatch.tap()

        let row = text(containing: title, in: app)
        XCTAssertTrue(find(row, in: app), "The new event is not on Today.")
        snap("Event on Today")

        // Change it: the form opens on the event, and Save puts the new title on the row.
        row.swipeLeft()
        app.buttons["Edit"].firstMatch.tap()
        let editing = app.textFields["Title"].firstMatch
        XCTAssertTrue(editing.waitForExistence(timeout: 5))
        XCTAssertEqual(editing.value as? String, title)
        editing.tap()
        editing.typeText(" moved")
        app.buttons["Save"].firstMatch.tap()
        let moved = text(containing: "\(title) moved", in: app)
        XCTAssertTrue(find(moved, in: app), "The changed title is not on Today.")
        snap("Event changed")

        // Delete always takes a second tap (rule 4).
        moved.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        let confirm = app.buttons["Delete event"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Delete did not ask first.")
        XCTAssertTrue(moved.exists, "The event went before the delete was confirmed.")
        snap("Delete asks first")
        confirm.tap()
        let done = app.alerts["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.buttons["OK"].tap()
        XCTAssertTrue(moved.waitForNonExistence(timeout: 5), "The event is still on Today after Delete.")
        snap("Event deleted")
    }

    /// Reminders on, a reminder added, ticked off, then deleted.
    @MainActor
    func testAddTickOffAndDeleteAReminder() throws {
        let app = launch()
        open("To do", in: app)
        XCTAssertTrue(app.staticTexts["Reminders are off"].waitForExistence(timeout: 5),
                      "A fresh install reads no reminders until they are turned on.")

        turnOn("Reminders", in: app)
        open("To do", in: app)
        let add = app.buttons["Add reminder"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Reminders could not be set to read and write.")
        add.tap()

        let title = "Water the plants \(Int.random(in: 1000...9999))"
        let field = app.textFields["Title"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(title)
        snap("New reminder form")
        app.buttons["Add"].firstMatch.tap()

        let tick = app.buttons["Mark \(title) as done"].firstMatch
        XCTAssertTrue(find(tick, in: app), "The new reminder is not on To do.")
        snap("Reminder on To do")
        tick.tap()

        let untick = app.buttons["Mark \(title) as not done"].firstMatch
        XCTAssertTrue(find(untick, in: app), "The reminder was not ticked off.")
        snap("Reminder ticked off")

        // Swipe on the title: the tick is too small to drag the row by.
        text(containing: title, in: app).swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(untick.waitForNonExistence(timeout: 5), "The reminder is still on To do after Delete.")
        snap("Reminder deleted")
    }

    /// A fact added to Memory is listed as the person's own, and can be deleted (rule 6).
    @MainActor
    func testRememberAndForgetAFact() throws {
        let app = launch()
        open("Settings", in: app)
        reach(app.buttons["Memory"].firstMatch, in: app)

        let fact = "Robin drives on Tuesdays"
        let field = app.textFields["Add a fact, such as who drives on Tuesdays"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(fact)
        app.buttons["Remember"].firstMatch.tap()

        let row = app.staticTexts[fact].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The fact is not listed in Memory.")
        XCTAssertTrue(app.staticTexts["Added by you"].firstMatch.exists, "The fact doesn't say where it came from.")
        XCTAssertNotEqual(field.value as? String, fact, "The field was not cleared for the next fact.")
        snap("Fact in Memory")

        row.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "The fact is still in Memory after Delete.")
        snap("Fact deleted")
    }

    /// With no AI model, a typed line still becomes an event to check, read by plain code. And with
    /// Calendars off, the form says so and can't add it.
    @MainActor
    func testQuickAddWithNoBrainFillsInTheForm() throws {
        let app = launch()
        open("Ask", in: app)
        let quickAdd = app.buttons["Add to calendar"].firstMatch
        try XCTSkipUnless(quickAdd.waitForExistence(timeout: 5),
                          "Apple's model runs here, so Ask shows the conversation instead of Quick add.")

        // A field that grows to several lines can show up as a text view.
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        field.tap()
        field.typeText("Swimming tomorrow 5pm")
        snap("Quick add")
        quickAdd.tap()

        XCTAssertTrue(app.navigationBars["New event"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Title"].firstMatch.value as? String, "Swimming")
        XCTAssertFalse(app.buttons["Add"].firstMatch.isEnabled, "Add is offered while Calendars are off.")
        snap("Quick add filled in the form")
        app.buttons["Cancel"].firstMatch.tap()
    }

    // MARK: Helpers

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-InglenookUITestMode"]
        app.launch()
        return app
    }

    /// Keeps a picture of the screen in the test report, whether the test passes or fails.
    @MainActor
    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Sets a source to Read and write in Settings, Connections, allowing it when iOS asks.
    @MainActor
    private func turnOn(_ source: String, in app: XCUIApplication) {
        open("Settings", in: app)
        reach(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Connections'")).firstMatch, in: app)
        reach(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", source)).firstMatch, in: app)
        reach(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inglenook may'")).firstMatch, in: app)
        app.buttons["Read and write"].firstMatch.tap()
        // iOS asks the first time, unless the simulator was given the permission beforehand, as in CI.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"].firstMatch
        if allow.waitForExistence(timeout: 15) { allow.tap() }
        let chosen = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH 'Inglenook may' AND (label CONTAINS 'Read and write' OR value CONTAINS 'Read and write')")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 10), "\(source) could not be set to read and write.")
        snap("\(source) set to read and write")
    }

    @MainActor
    private func text(containing words: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Waits for a row, looking down the list if it is below the fold.
    @MainActor
    private func find(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        var swipes = 0
        while !(element.waitForExistence(timeout: 3) && element.isHittable) && swipes < 5 {
            app.swipeUp()
            swipes += 1
        }
        return element.exists && element.isHittable
    }

    /// Scrolls to a row if it is below the fold, then taps it.
    @MainActor
    private func reach(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(find(element, in: app), "Could not find \(element)")
        element.tap()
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
