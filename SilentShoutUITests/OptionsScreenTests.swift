import XCTest

final class OptionsScreenTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Every option in every row is reachable by swiping and is still chosen after a relaunch;
    /// swiping past the last keeps it (no wrap); the way back reaches the first again.
    @MainActor
    func testEveryOptionIsReachableAndSurvivesRelaunch() {
        let rows = [
            ("font", ["Pencil", "Red dry-erase marker", "Keyboard"]),
            ("texture", ["Notecard", "Whiteboard", "Cardboard"]),
            ("lettering", ["Scale your note", "Scroll your note"]),
        ]
        var app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        var options = OptionsScreen(app: app)
        XCTAssertTrue(options.carousel("font").waitForExistence(timeout: 30))
        for (key, values) in rows {
            XCTAssertEqual(options.value(of: key), values[0], key)
            for value in values.dropFirst() {
                options.carousel(key).swipeLeft()
                XCTAssertTrue(options.waitForValue(value, of: key), "\(key) is \(options.value(of: key) ?? "nil"), expected \(value)")
            }
        }
        // Past the last presentation option: still the last.
        options.carousel("lettering").swipeLeft()
        XCTAssertTrue(options.waitForValue("Scroll your note", of: "lettering"))

        app.terminate()
        app = XCUIApplication.optionsApp(reset: false)
        app.launch()
        options = OptionsScreen(app: app)
        XCTAssertTrue(options.carousel("font").waitForExistence(timeout: 30))
        for (key, values) in rows {
            XCTAssertEqual(options.value(of: key), values.last, "\(key) after relaunch")
        }
        // And back to the first of each.
        for (key, values) in rows {
            for value in values.dropLast().reversed() {
                options.carousel(key).swipeRight()
                XCTAssertTrue(options.waitForValue(value, of: key), "\(key) back to \(value)")
            }
        }
        app.terminate()
        app = XCUIApplication.optionsApp(reset: false)
        app.launch()
        options = OptionsScreen(app: app)
        XCTAssertTrue(options.carousel("font").waitForExistence(timeout: 30))
        for (key, values) in rows {
            XCTAssertEqual(options.value(of: key), values.first, "\(key) after the second relaunch")
        }
    }

    /// The system page indicator under a row moves it a page when tapped beside the lit dot.
    @MainActor
    func testPageIndicatorTapMovesThePage() {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        let options = OptionsScreen(app: app)
        XCTAssertTrue(options.dots("font").waitForExistence(timeout: 30))
        options.dots("font").coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(options.waitForValue("Red dry-erase marker", of: "font"), "a tap right of the lit dot moves on")
        options.dots("font").coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        XCTAssertTrue(options.waitForValue("Pencil", of: "font"), "and left of it, back")
        // The Background row's indicator has a dot for the photo page.
        options.dots("texture").coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(options.waitForValue("Whiteboard", of: "texture"))
    }

    @MainActor
    func testHelpCalloutsToggleOnAndOff() {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        let options = OptionsScreen(app: app)
        XCTAssertTrue(options.helpButton.waitForExistence(timeout: 30))
        let labels = ["font": "Writing Tool", "texture": "Background", "lettering": "Presentation"]

        for key in labels.keys { XCTAssertFalse(options.bubble(key).exists, "\(key) callout shown before help") }
        XCTAssertFalse(options.helpButton.isSelected)

        options.helpButton.tap()
        for (key, label) in labels {
            XCTAssertTrue(options.bubble(key).waitForExistence(timeout: 3), "\(key) callout missing")
            XCTAssertEqual(options.bubble(key).label, label)
        }
        XCTAssertTrue(options.helpButton.isSelected)
        // Each callout sits above its own row's object.
        for (key, _) in labels {
            XCTAssertLessThan(options.bubble(key).frame.maxY, options.carousel(key).frame.midY, "\(key) callout above its object")
            XCTAssertGreaterThan(options.bubble(key).frame.maxY, options.carousel(key).frame.minY - 40, "\(key) callout near its object")
        }

        // The callouts never block touches: the rows still work under them.
        options.carousel("font").swipeLeft()
        XCTAssertTrue(options.waitForValue("Red dry-erase marker", of: "font"))

        options.helpButton.tap()
        let gone = NSPredicate(format: "exists == false")
        for key in labels.keys {
            let expectation = XCTNSPredicateExpectation(predicate: gone, object: options.bubble(key))
            XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 3), .completed, "\(key) callout still shown")
        }
        XCTAssertFalse(options.helpButton.isSelected)
    }

    /// Next lifts the paper into Editing; back lands on Options with the same choices.
    @MainActor
    func testNextOpensEditingAndBackReturnsWithTheSameChoices() {
        let app = XCUIApplication.optionsApp(font: 1, texture: 2, lettering: 1)
        app.launch()
        let options = OptionsScreen(app: app)
        let editing = EditingScreen(app: app)
        XCTAssertTrue(options.nextButton.waitForExistence(timeout: 30))
        XCTAssertEqual(options.nextButton.label, "Shout")

        options.nextButton.tap()
        XCTAssertTrue(options.waitForScreen("editing"))
        XCTAssertTrue(editing.textField.exists)
        XCTAssertTrue(editing.preview.exists)
        XCTAssertTrue(editing.waitForFocus())

        editing.backButton.tap()
        XCTAssertTrue(options.waitForScreen("options"))
        XCTAssertTrue(editing.waitUntilGone(editing.textField))
        XCTAssertTrue(options.nextButton.isHittable)
        XCTAssertEqual(options.value(of: "font"), "Red dry-erase marker")
        XCTAssertEqual(options.value(of: "texture"), "Cardboard")
        XCTAssertEqual(options.value(of: "lettering"), "Scroll your note")
    }

    /// A drag from the leading edge of Editing goes back to Options, as a back swipe would.
    @MainActor
    func testEdgeSwipeReturnsToOptions() {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        let options = OptionsScreen(app: app)
        let editing = EditingScreen(app: app)
        editing.open()
        XCTAssertTrue(options.waitForScreen("editing"))
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.35)).withOffset(CGVector(dx: 4, dy: 0))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.35)).withOffset(CGVector(dx: 220, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(options.waitForScreen("options"))
        XCTAssertTrue(editing.waitUntilGone(editing.textField))
    }

    /// With Reduce Motion the same flows work (the hand-off cross-fades, the rows page without
    /// the scale, the callouts fade).
    @MainActor
    func testReduceMotion() {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments.append("-UITestReduceMotion")
        app.launch()
        let options = OptionsScreen(app: app)
        let editing = EditingScreen(app: app)
        XCTAssertTrue(options.carousel("texture").waitForExistence(timeout: 30))
        options.carousel("texture").swipeLeft()
        XCTAssertTrue(options.waitForValue("Whiteboard", of: "texture"))
        options.helpButton.tap()
        XCTAssertTrue(options.bubble("texture").waitForExistence(timeout: 3))
        options.helpButton.tap()
        XCTAssertTrue(editing.waitUntilGone(options.bubble("texture")))

        options.nextButton.tap()
        XCTAssertTrue(options.waitForScreen("editing"))
        XCTAssertTrue(editing.waitForFocus())
        editing.backButton.tap()
        XCTAssertTrue(options.waitForScreen("options"))
        XCTAssertEqual(options.value(of: "texture"), "Whiteboard")
    }

    /// Screenshots of the Options screen, help off and help on, kept in the result bundle.
    @MainActor
    func testScreenshots() {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        let options = OptionsScreen(app: app)
        XCTAssertTrue(options.helpButton.waitForExistence(timeout: 30))
        sleep(1) // pictures only
        attach(app.screenshot(), name: "options")

        options.helpButton.tap()
        XCTAssertTrue(options.bubble("lettering").waitForExistence(timeout: 3))
        sleep(1) // pictures only: let the callouts' spring finish
        attach(app.screenshot(), name: "options-help")
    }

    private func attach(_ screenshot: XCUIScreenshot, name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
