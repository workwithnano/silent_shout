import XCTest

/// Every way out of the shout, used the way a person holding the phone uses it: the shout is
/// started by turning the phone on its side, and the phone is still on its side when the toolbar
/// button is pressed (issue #4: on a real phone, none of the exits left the shout).
///
/// `ShoutScreenTests` covers the same buttons from a Done-key shout with the phone upright.
final class ShoutExitTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
    }

    /// Opens Editing on a fresh app, types `message` and turns the phone to `orientation`, which
    /// starts the shout. Returns once the app has seen the turn and the shout has finished
    /// presenting.
    @MainActor
    private func shoutByTurning(
        to orientation: UIDeviceOrientation,
        message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> (XCUIApplication, EditingScreen, ShoutScreen) {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open(file: file, line: line)
        editing.textField.typeText(message)
        XCTAssertTrue(editing.waitForPreview(message), file: file, line: line)
        XCUIDevice.shared.orientation = orientation
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout(message), "turning the phone starts the shout", file: file, line: line)
        XCTAssertTrue(shout.waitUntilPresented(), "the shout finished presenting", file: file, line: line)
        return (app, editing, shout)
    }

    /// Back with the phone still on its side returns to Editing with the keyboard up.
    @MainActor
    func testBackWhileLandscapeReturnsToEditing() {
        let (_, editing, shout) = shoutByTurning(to: .landscapeLeft, message: "Over here")
        shout.showToolbar()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone(), "back leaves the shout with the phone on its side")
        XCTAssertTrue(editing.waitForFocus(), "Editing has the keyboard again")
        XCTAssertTrue(editing.waitForField("Over here"))
    }

    /// The same from the other landscape, where the shout is presented the other way round.
    @MainActor
    func testBackWhileLandscapeRightReturnsToEditing() {
        let (_, editing, shout) = shoutByTurning(to: .landscapeRight, message: "This way")
        shout.showToolbar()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone(), "back leaves the shout with the phone on its side")
        XCTAssertTrue(editing.waitForFocus(), "Editing has the keyboard again")
        XCTAssertTrue(editing.waitForField("This way"))
    }

    /// Double-back with the phone still on its side lands on Options.
    @MainActor
    func testDoubleBackWhileLandscapeReturnsToOptions() {
        let (app, editing, shout) = shoutByTurning(to: .landscapeLeft, message: "Gate B12")
        shout.showToolbar()
        shout.press(shout.doubleBack)
        XCTAssertTrue(shout.waitUntilGone(), "double-back leaves the shout with the phone on its side")
        let next = app.buttons["options.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5), "double-back lands on Options")
        XCTAssertTrue(editing.waitUntilGone(editing.textField), "Editing was popped")
        XCTAssertTrue(next.isHittable)
    }

    /// Turning the phone upright (no toolbar) returns to Editing.
    @MainActor
    func testTurningUprightReturnsToEditing() {
        let (_, editing, shout) = shoutByTurning(to: .landscapeLeft, message: "Upright")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shout.waitUntilGone(), "turning upright leaves the shout")
        XCTAssertTrue(editing.waitForFocus())
        XCTAssertTrue(editing.waitForField("Upright"))
    }

    /// Turned on its side and straight back upright, before the shout has finished coming in:
    /// it still leaves (the leave waits for the presentation, then goes).
    @MainActor
    func testTurningUprightDuringThePresentationLeaves() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        editing.textField.typeText("Quick")
        XCTAssertTrue(editing.waitForPreview("Quick"))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCUIDevice.shared.orientation = .portrait
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(editing.waitForFocus(timeout: 10), "back on Editing with the keyboard")
        XCTAssertFalse(shout.text.exists, "the shout has gone")
    }

    /// A Done-key shout, then the phone turned on its side (as the user is expected to), then
    /// back while it is still on its side.
    @MainActor
    func testDoneShoutBackAfterTurningToLandscape() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        editing.textField.typeText("Hello\n")
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout("Hello"))
        XCTAssertTrue(shout.waitUntilPresented())
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertEqual(shout.stateAfterTurning(to: "landscapeLeft"), "landscapeLeft shouting")
        shout.showToolbar()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone(), "back leaves the shout with the phone on its side")
        XCTAssertTrue(editing.waitForFocus())
    }

    /// After leaving with the phone on its side, a second shout starts and leaves normally:
    /// nothing from the first one is left behind (the presenter's state, the orientation lock).
    @MainActor
    func testSecondShoutAfterLeavingWhileLandscape() {
        let (_, editing, shout) = shoutByTurning(to: .landscapeLeft, message: "Again")
        shout.showToolbar()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone())
        XCTAssertTrue(editing.waitForFocus())

        // Upright, then on its side again: a new shout.
        XCUIDevice.shared.orientation = .portrait
        editing.textField.typeText("\n")
        XCTAssertTrue(shout.waitForShout("Again"), "a second shout starts")
        XCTAssertTrue(shout.waitUntilPresented())
        shout.showToolbar()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone(), "and leaves")
        XCTAssertTrue(editing.waitForFocus())
    }
}

/// The safety net: if the rotation to portrait never reports back, the shout dissolves anyway
/// and the app ends upright on Editing (`ShoutLeaveSequence`; the hook makes the leaving shout
/// ignore its rotation's transition).
final class ShoutExitSafetyNetTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
    }

    @MainActor
    func testBackLeavesWhenTheRotationNeverReportsBack() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments.append("-UITestIgnoreShoutRotation")
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        editing.textField.typeText("Stuck?")
        XCTAssertTrue(editing.waitForPreview("Stuck?"))
        XCUIDevice.shared.orientation = .landscapeLeft
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout("Stuck?"))
        shout.showToolbar()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone(), "the shout dissolves without the rotation's report")
        XCTAssertTrue(editing.waitForFocus(), "Editing has the keyboard again")
        XCTAssertTrue(app.textFields["editing.textField"].isHittable, "and Editing is upright and usable")
    }

    @MainActor
    func testTurningUprightLeavesWhenTheRotationNeverReportsBack() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments.append("-UITestIgnoreShoutRotation")
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        editing.textField.typeText("Upright")
        XCTAssertTrue(editing.waitForPreview("Upright"))
        XCUIDevice.shared.orientation = .landscapeRight
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout("Upright"))
        XCTAssertTrue(shout.waitUntilPresented())
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shout.waitUntilGone(), "the shout dissolves without the rotation's report")
        XCTAssertTrue(editing.waitForFocus())
    }
}
