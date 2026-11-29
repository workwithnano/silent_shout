import XCTest

/// The shout on the stage: started by Done, the controls, double-back, the leave rule, scroll
/// mode, and pictures. `ShoutExitTests` covers every exit with the phone held on its side.
final class ShoutScreenTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
    }

    /// Opens Editing on a fresh app, types `message` and presses Done.
    @MainActor
    private func shoutWithDone(_ app: XCUIApplication, message: String) -> (EditingScreen, ShoutScreen) {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        editing.textField.typeText(message)
        XCTAssertTrue(editing.waitForPreview(message))
        editing.textField.typeText("\n") // the Done key
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout(message), "the shout shows the message")
        return (editing, shout)
    }

    /// Done with the phone upright puts the sign on its side (landscape right, as the original
    /// did): the message as one element, no controls until a tap, a second tap hides them, and
    /// the shout stays up while the phone stays upright.
    @MainActor
    func testDoneShowsTheSignAndTapTogglesControls() {
        let (editing, shout) = shoutWithDone(.optionsApp(reset: true), message: "Go team")
        XCTAssertTrue(shout.waitUntilPresented())
        XCTAssertEqual(shout.side.value as? String, "landscapeLeft", "on its side as interface landscape right")
        XCTAssertEqual(shout.text.value as? String, "", "fit mode does not scroll")
        XCTAssertTrue(shout.waitForControls(visible: false), "the controls start hidden")
        // The sign covers Editing: a touch where the text field was lands on the sign.
        // (XCUITest's own `isHittable` is no guide here: it reads the accessibility order, in
        // which the field, lowest on the screen, now comes after the full-screen sign.)
        let field = editing.textField.frame
        let appWindow = shout.app.windows.firstMatch
        appWindow.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: field.midX, dy: field.midY)).tap()
        XCTAssertTrue(shout.waitForControls(visible: true), "the touch reached the sign")
        appWindow.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: field.midX, dy: field.midY)).tap()
        XCTAssertTrue(shout.waitForControls(visible: false))

        shout.showControls()
        XCTAssertEqual(shout.back.label, "Back 1 Step")
        XCTAssertEqual(shout.doubleBack.label, "Back 2 Steps")
        XCTAssertEqual(shout.share.label, "Export Shout")
        // On the sign's top edge, which is the screen's right edge on this side, clear of the
        // Dynamic Island strip (the screen's top) and the home indicator (its bottom).
        let window = shout.app.windows.firstMatch.frame
        for control in [shout.doubleBack, shout.back, shout.share] {
            XCTAssertGreaterThan(control.frame.midX, window.width * 0.75, "\(control.identifier) is at the sign's top edge")
            XCTAssertGreaterThan(control.frame.minY, 62)
            XCTAssertLessThan(control.frame.maxY, window.height - 34)
        }
        XCTAssertLessThan(shout.doubleBack.frame.midY, shout.back.frame.midY, "double-back leads")
        XCTAssertGreaterThan(shout.share.frame.midY, window.height * 0.75, "export at the trailing end")

        // A tap near a short edge of the screen (outside the canvas) counts too.
        shout.app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        XCTAssertTrue(shout.waitForControls(visible: false), "a second tap hides them")
        XCTAssertTrue(shout.text.exists, "still shouting with the phone upright")

        shout.showControls()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone())
        XCTAssertTrue(editing.waitForFocus(), "back returns to Editing with the keyboard up")
        XCTAssertTrue(editing.waitForField("Go team"))
        XCTAssertTrue(shout.waitUntilSettledInEditing())
    }

    /// Double-back goes past Editing to Options; the message is still there next time.
    @MainActor
    func testDoubleBackReturnsToOptions() {
        let app = XCUIApplication.optionsApp(reset: true)
        let (editing, shout) = shoutWithDone(app, message: "See you")
        shout.showControls()
        shout.press(shout.doubleBack)

        XCTAssertTrue(shout.waitUntilGone())
        let next = app.buttons["options.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(editing.waitUntilGone(editing.textField), "Editing was left")
        XCTAssertTrue(OptionsScreen(app: app).waitForScreen("options"), "the card landed in its row")
        XCTAssertTrue(next.isHittable)

        next.tap()
        XCTAssertTrue(editing.waitForField("See you"))
        XCTAssertTrue(editing.waitForFocus())
    }

    /// Turning the phone on its side starts the shout, turning it to the other side keeps it
    /// (a half turn), and turning it upright returns to Editing with the keyboard up.
    @MainActor
    func testTurningStartsTheShoutAndUprightEndsIt() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        editing.textField.typeText("Over here")
        XCTAssertTrue(editing.waitForPreview("Over here"))

        XCUIDevice.shared.orientation = .landscapeRight
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout("Over here"))
        XCTAssertTrue(shout.waitForSide("landscapeRight"))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(shout.waitForSide("landscapeLeft"), "the sign turned to stay upright")
        shout.showControls() // still up, and still takes taps
        XCTAssertTrue(shout.text.exists)

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shout.waitUntilGone(), "turning upright leaves the shout")
        XCTAssertTrue(editing.waitForFocus())
        XCTAssertTrue(editing.waitForField("Over here"))
    }

    /// A shout started by Done with the phone upright leaves on portrait only after the phone
    /// has been on its side (ShoutLeaveRule).
    @MainActor
    func testDoneShoutLeavesOnPortraitOnlyAfterLandscape() {
        let (editing, shout) = shoutWithDone(.optionsApp(reset: true), message: "Wait")
        // Upright the whole time: a full controls round trip later it is still up.
        shout.showControls()
        shout.tapSign()
        XCTAssertTrue(shout.waitForControls(visible: false))
        XCTAssertTrue(shout.text.exists)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertEqual(shout.stateAfterTurning(to: "landscapeLeft"), "landscapeLeft shouting")
        shout.showControls()
        XCTAssertTrue(shout.text.exists)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shout.waitUntilGone())
        XCTAssertTrue(editing.waitForFocus())
    }

    /// Scroll mode: the message runs as a marquee; a short message sits still.
    @MainActor
    func testScrollModeShowsTheMarquee() {
        let app = XCUIApplication.optionsApp(lettering: 1)
        let long = "Can you pick up milk on the way home?"
        let (editing, shout) = shoutWithDone(app, message: long)
        XCTAssertTrue(shout.waitForValue("Scrolling"), "a long message scrolls")

        shout.showControls()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone())
        XCTAssertTrue(editing.waitForFocus())
        editing.clearButton.tap()
        XCTAssertTrue(editing.waitForField(""))
        editing.textField.typeText("Hi\n")
        XCTAssertTrue(shout.waitForShout("Hi"))
        XCTAssertEqual(shout.text.value as? String, "", "a short message does not scroll")
        XCTAssertTrue(shout.waitUntilPresented())
        // And it sits still: the middle band of the screen is the same picture twice.
        let first = middleBand(app)
        let still = NSPredicate { _, _ in MainActor.assumeIsolated { Self.changed(first, self.middleBand(app)) == 0 } }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: still, object: nil)], timeout: 5), .completed,
                       "a message that fits does not move")
    }

    /// The marquee really moves on screen (Core Animation moves it in the render server, so
    /// only the pixels show it): the middle band of the sign changes while the shout is up.
    @MainActor
    func testMarqueeMovesOnScreen() {
        let app = XCUIApplication.optionsApp(font: 1, texture: 0, lettering: 1)
        let message = "Happy birthday Sam! We are over here by the cake"
        let (_, shout) = shoutWithDone(app, message: message)
        XCTAssertTrue(shout.waitForValue("Scrolling"))
        XCTAssertTrue(shout.waitUntilPresented())

        let first = middleBand(app)
        let moved = NSPredicate { _, _ in MainActor.assumeIsolated { Self.changed(first, self.middleBand(app)) >= 6 } }
        let expectation = XCTNSPredicateExpectation(predicate: moved, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 10), .completed, "the text moves across the sign")
        // And keeps moving (past the lead-in, into the repeating part).
        let second = middleBand(app)
        let movedAgain = NSPredicate { _, _ in MainActor.assumeIsolated { Self.changed(second, self.middleBand(app)) >= 6 } }
        let again = XCTNSPredicateExpectation(predicate: movedAgain, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [again], timeout: 10), .completed, "the text is still moving")
    }

    /// The sign's middle band (its vertical centre runs down the middle of the portrait screen).
    @MainActor
    private func middleBand(_ app: XCUIApplication) -> [(r: Int, g: Int, b: Int)] {
        let probe = PixelProbe(app: app)
        return stride(from: 0.04, through: 0.96, by: 0.02).flatMap { y in [0.47, 0.5, 0.53].map { probe.color(atNormalized: $0, y) } }
    }

    private static func changed(_ a: [(r: Int, g: Int, b: Int)], _ b: [(r: Int, g: Int, b: Int)]) -> Int {
        zip(a, b).filter { abs($0.r - $1.r) + abs($0.g - $1.g) + abs($0.b - $1.b) > 90 }.count
    }

    /// Pictures for the record (kept in the result bundle): fit with a short and a long message,
    /// scroll, the sign on each side with its controls, and the export buttons expanded.
    @MainActor
    func testScreenshots() {
        let shots: [(name: String, font: Int, texture: Int, lettering: Int, message: String, orientation: UIDeviceOrientation, controls: Bool, export: Bool)] = [
            ("shout-fit-short", 0, 0, 0, "Hi Mom!", .landscapeLeft, false, false),
            ("shout-fit-long", 1, 1, 0, "Can you pick up milk, eggs and bread on the way home? Also the dry cleaning, it closes at six", .landscapeRight, false, false),
            ("shout-scroll", 2, 2, 1, "Welcome home from Kyoto, Grandma and Grandpa!", .landscapeLeft, false, false),
            ("shout-controls-left", 1, 0, 0, "Happy birthday Sam!", .landscapeLeft, true, false),
            ("shout-controls-right", 0, 2, 0, "Gate B12", .landscapeRight, true, false),
            ("shout-export-expanded", 1, 0, 0, "Happy birthday Sam!", .landscapeLeft, true, true),
        ]
        for shot in shots {
            XCUIDevice.shared.orientation = .portrait
            let app = XCUIApplication.optionsApp(font: shot.font, texture: shot.texture, lettering: shot.lettering)
            app.launch()
            let editing = EditingScreen(app: app)
            editing.open()
            editing.textField.typeText(shot.message)
            XCTAssertTrue(editing.waitForPreview(shot.message))
            XCUIDevice.shared.orientation = shot.orientation
            let shout = ShoutScreen(app: app)
            XCTAssertTrue(shout.waitForShout(shot.message), shot.name)
            XCTAssertTrue(shout.waitUntilPresented())
            if shot.controls { shout.showControls() }
            if shot.export {
                shout.press(shout.share)
                XCTAssertTrue(shout.waitForExport(expanded: true))
            }
            sleep(1) // pictures only: let the controls' spring settle; no assertion depends on it
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = shot.name
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
    }
}
