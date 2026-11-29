import XCTest

/// Every way out of the shout, used the way a person holding the phone uses it: the shout is
/// started by turning the phone on its side, and the phone is still on its side when a control
/// is pressed (issue #4). Also half turns and moves interrupted mid-way.
///
/// `ShoutScreenTests` covers the same controls from a Done-key shout with the phone upright.
final class ShoutExitTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
    }

    /// Opens Editing on a fresh app, types `message` and turns the phone to `orientation`, which
    /// starts the shout. Returns once the sign is up and still.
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
        XCTAssertTrue(shout.waitUntilPresented(), "the sign is up", file: file, line: line)
        return (app, editing, shout)
    }

    /// Back with the phone still on its side returns to Editing with the keyboard up.
    @MainActor
    func testBackWhileLandscapeLeftReturnsToEditing() {
        let (_, editing, shout) = shoutByTurning(to: .landscapeLeft, message: "Over here")
        XCTAssertEqual(shout.side.value as? String, "landscapeLeft")
        shout.showControls()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone(), "back leaves the shout with the phone on its side")
        XCTAssertTrue(editing.waitForFocus(), "Editing has the keyboard again")
        XCTAssertTrue(editing.waitForField("Over here"))
        XCTAssertTrue(shout.waitUntilSettledInEditing())
    }

    /// The same from the other side, where the sign is turned the other way.
    @MainActor
    func testBackWhileLandscapeRightReturnsToEditing() {
        let (_, editing, shout) = shoutByTurning(to: .landscapeRight, message: "This way")
        XCTAssertEqual(shout.side.value as? String, "landscapeRight")
        shout.showControls()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone(), "back leaves the shout with the phone on its side")
        XCTAssertTrue(editing.waitForFocus(), "Editing has the keyboard again")
        XCTAssertTrue(editing.waitForField("This way"))
    }

    /// Double-back with the phone still on its side lands on Options.
    @MainActor
    func testDoubleBackWhileLandscapeReturnsToOptions() {
        let (app, editing, shout) = shoutByTurning(to: .landscapeRight, message: "Gate B12")
        shout.showControls()
        shout.press(shout.doubleBack)
        XCTAssertTrue(shout.waitUntilGone(), "double-back leaves the shout with the phone on its side")
        let next = app.buttons["options.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5), "double-back lands on Options")
        XCTAssertTrue(editing.waitUntilGone(editing.textField), "Editing was left")
        XCTAssertTrue(OptionsScreen(app: app).waitForScreen("options"), "the card landed in its row")
        XCTAssertTrue(next.isHittable)
    }

    /// Turning the phone upright (no controls) returns to Editing.
    @MainActor
    func testTurningUprightReturnsToEditing() {
        let (_, editing, shout) = shoutByTurning(to: .landscapeLeft, message: "Upright")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shout.waitUntilGone(), "turning upright leaves the shout")
        XCTAssertTrue(editing.waitForFocus())
        XCTAssertTrue(editing.waitForField("Upright"))
        XCTAssertTrue(shout.waitUntilSettledInEditing())
    }

    /// From one side to the other: a half turn, the shout stays, the controls come along.
    @MainActor
    func testHalfTurnKeepsTheShout() {
        let (_, _, shout) = shoutByTurning(to: .landscapeLeft, message: "Half turn")
        shout.showControls()
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(shout.waitForSide("landscapeRight"), "the sign turned to stay upright")
        XCTAssertTrue(shout.text.exists)
        XCTAssertTrue(shout.waitForControls(visible: true), "the controls turned with it")
        // Now on the sign's top edge for this side: the screen's left edge.
        XCTAssertLessThan(shout.back.frame.midX, shout.app.windows.firstMatch.frame.width * 0.25, "the controls turned with the sign")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(shout.waitForSide("landscapeLeft"))
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone())
    }

    /// Turned on its side and straight back upright, before the sign has finished coming in:
    /// the move reverses and the card settles back with the keyboard.
    @MainActor
    func testTurningUprightDuringTheMoveReverses() {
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
        XCTAssertTrue(shout.waitUntilSettledInEditing(), "back on Editing, settled")
        XCTAssertTrue(editing.waitForFocus(timeout: 10), "with the keyboard")
        XCTAssertFalse(shout.text.exists, "the shout has gone")
    }

    /// Start, leave and start again in quick succession: whatever the interruptions, the stage
    /// ends in one consistent state (the sign up and still), and then leaves normally.
    @MainActor
    func testStartLeaveStartQuicklyEndsConsistent() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.optionsApp(reset: true)
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        editing.textField.typeText("Again and again")
        XCTAssertTrue(editing.waitForPreview("Again and again"))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.orientation = .landscapeRight
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout("Again and again"))
        XCTAssertTrue(shout.waitForSide("landscapeRight"), "up and still on the last side")
        XCTAssertEqual(shout.stateAfterTurning(to: "landscapeRight"), "landscapeRight shouting")
        shout.showControls()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone())
        XCTAssertTrue(shout.waitUntilSettledInEditing())
        XCTAssertTrue(editing.waitForFocus())
        XCTAssertTrue(editing.waitForField("Again and again"))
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
        XCTAssertTrue(shout.waitForSide("landscapeLeft"), "already the side a Done shout shows")
        shout.showControls()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone(), "back leaves the shout with the phone on its side")
        XCTAssertTrue(editing.waitForFocus())
    }

    /// After leaving with the phone on its side, a second shout starts and leaves normally:
    /// nothing from the first one is left behind.
    @MainActor
    func testSecondShoutAfterLeavingWhileLandscape() {
        let (_, editing, shout) = shoutByTurning(to: .landscapeLeft, message: "Again")
        shout.showControls()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone())
        XCTAssertTrue(editing.waitForFocus())

        // Upright, then Done: a new shout.
        XCUIDevice.shared.orientation = .portrait
        editing.textField.typeText("\n")
        XCTAssertTrue(shout.waitForShout("Again"), "a second shout starts")
        shout.showControls()
        XCTAssertTrue(shout.waitForControls(visible: true))
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone(), "and leaves")
        XCTAssertTrue(editing.waitForFocus())
    }
}

/// Reduce Motion (`-UITestReduceMotion` stands in for the setting): the card and the sign
/// cross-fade instead of moving; every way in and out still works and ends settled.
final class ShoutReduceMotionTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
    }

    @MainActor
    func testStartTurnAndLeaveWithReduceMotion() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments.append("-UITestReduceMotion")
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        editing.textField.typeText("Quietly")
        XCTAssertTrue(editing.waitForPreview("Quietly"))
        XCUIDevice.shared.orientation = .landscapeRight
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout("Quietly"))
        XCTAssertTrue(shout.waitForSide("landscapeRight"))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(shout.waitForSide("landscapeLeft"), "a half turn, cross-faded")
        shout.showControls()
        shout.press(shout.back)
        XCTAssertTrue(shout.waitUntilGone())
        XCTAssertTrue(shout.waitUntilSettledInEditing())
        XCTAssertTrue(editing.waitForFocus())

        XCUIDevice.shared.orientation = .portrait
        editing.textField.typeText("\n")
        XCTAssertTrue(shout.waitForShout("Quietly"))
        XCTAssertTrue(shout.waitUntilPresented())
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertEqual(shout.stateAfterTurning(to: "landscapeLeft"), "landscapeLeft shouting")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shout.waitUntilGone(), "turning upright leaves")
        XCTAssertTrue(shout.waitUntilSettledInEditing())
        XCTAssertTrue(editing.waitForFocus())

        // Double-back: the sign fades out and Options fades in.
        editing.textField.typeText("\n")
        XCTAssertTrue(shout.waitUntilPresented())
        shout.showControls()
        shout.press(shout.doubleBack)
        let options = OptionsScreen(app: app)
        XCTAssertTrue(options.waitForScreen("options"), "double-back lands on Options")
        XCTAssertTrue(shout.waitUntilGone())
    }
}
