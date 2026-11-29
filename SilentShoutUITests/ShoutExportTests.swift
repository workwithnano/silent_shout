import XCTest

/// Export on the sign: the export button expands in place into "Save to Camera Roll" and "Send
/// in iMessage". Saving uses the app's fake photo library (`-UITestPhotoSaver saved|denied`):
/// the real one would show a device-wide permission prompt and add pictures to the shared
/// simulator's library. Messages uses a stand-in composer (`-UITestMessages`), since the
/// simulator cannot send.
final class ShoutExportTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
    }

    /// Opens Editing, types `message` and turns the phone on its side.
    @MainActor
    private func shout(_ app: XCUIApplication, message: String, turning orientation: UIDeviceOrientation = .landscapeLeft) -> (EditingScreen, ShoutScreen) {
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        editing.textField.typeText(message)
        XCTAssertTrue(editing.waitForPreview(message))
        XCUIDevice.shared.orientation = orientation
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout(message))
        XCTAssertTrue(shout.waitUntilPresented())
        return (editing, shout)
    }

    /// The export button comes and goes with the controls; it expands into the original's
    /// choices (no iMessage in the simulator, which cannot send); a tap elsewhere folds them back
    /// without hiding the controls.
    @MainActor
    func testExportExpandsAndCollapses() {
        let (_, shout) = shout(.optionsApp(reset: true), message: "Go team")
        XCTAssertFalse(shout.share.exists, "no export button while the controls are hidden")
        shout.showControls()
        XCTAssertEqual(shout.share.label, "Export Shout")

        shout.press(shout.share)
        XCTAssertTrue(shout.waitForExport(expanded: true))
        XCTAssertEqual(shout.saveToCameraRoll.label, "Save to Camera Roll")
        XCTAssertGreaterThan(shout.saveToCameraRoll.frame.height, shout.saveToCameraRoll.frame.width, "a labelled button laid along the turned sign")
        XCTAssertFalse(shout.sendInMessages.exists, "the simulator cannot send messages, so the choice is not there")

        shout.text.tap()
        XCTAssertTrue(shout.waitForExport(expanded: false), "a tap elsewhere folds the choices back")
        XCTAssertTrue(shout.waitForControls(visible: true), "and leaves the controls showing")
        shout.text.tap()
        XCTAssertTrue(shout.waitForControls(visible: false), "the next tap hides them")

        // Shown again, export starts folded.
        shout.showControls()
        XCTAssertTrue(shout.waitForExport(expanded: false))
    }

    /// Save to Camera Roll: a brief confirmation on the sign, and the shout stays.
    @MainActor
    func testSaveToCameraRollConfirms() {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments += ["-UITestPhotoSaver", "saved"]
        let (_, shout) = shout(app, message: "Saved?", turning: .landscapeRight)
        shout.showControls()
        shout.press(shout.share)
        XCTAssertTrue(shout.waitForExport(expanded: true))
        shout.press(shout.saveToCameraRoll)
        XCTAssertTrue(shout.savedNote.waitForExistence(timeout: 5), "Saved to Photos shows")
        XCTAssertEqual(shout.savedNote.label, "Saved to Photos")
        XCTAssertTrue(shout.text.exists)
        XCTAssertTrue(shout.waitForExport(expanded: false), "the choices folded back")
        XCTAssertTrue(shout.waitUntilGone(shout.savedNote, timeout: 6), "and the note goes by itself")
    }

    /// Refused access: a short alert with a way to Settings; OK returns to the shout.
    @MainActor
    func testSaveDeniedOffersSettings() {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments += ["-UITestPhotoSaver", "denied"]
        let (_, shout) = shout(app, message: "No access")
        shout.showControls()
        shout.press(shout.share)
        XCTAssertTrue(shout.waitForExport(expanded: true))
        shout.press(shout.saveToCameraRoll)

        let alert = app.alerts["Can't Save to Photos"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.buttons["Settings"].exists)
        alert.buttons["OK"].tap()
        XCTAssertTrue(shout.waitUntilGone(alert))
        XCTAssertTrue(shout.text.exists)
        XCTAssertFalse(shout.savedNote.exists)
    }

    /// The save's alert covers the shout: turning the phone upright meanwhile keeps the shout
    /// (the alert is in portrait, so a person turns the phone to read it); closing the alert then
    /// leaves, as turning upright would have (SPEC.md section 1).
    @MainActor
    func testPortraitWhileTheAlertIsUpWaitsForIt() {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments += ["-UITestPhotoSaver", "denied"]
        let (editing, shout) = shout(app, message: "Turn")
        shout.showControls()
        shout.press(shout.share)
        XCTAssertTrue(shout.waitForExport(expanded: true))
        shout.press(shout.saveToCameraRoll)
        let alert = app.alerts["Can't Save to Photos"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))

        XCUIDevice.shared.orientation = .portrait
        XCTAssertEqual(shout.stateAfterTurning(to: "portrait"), "portrait shouting",
                       "the app saw the phone turn upright and kept the shout while the alert is up")
        alert.buttons["OK"].tap()
        XCTAssertTrue(shout.waitUntilGone(), "closing the alert upright leaves the shout")
        XCTAssertTrue(editing.waitForFocus())
    }

    /// Send in iMessage: the sign settles back into the card, the composer comes up over Editing
    /// in portrait with the shout attached at the screen's pixel size, and closing it leaves
    /// Editing with the keyboard up.
    @MainActor
    func testSendInMessagesComposesOverEditing() {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments.append("-UITestMessages")
        let (editing, shout) = shout(app, message: "Over here", turning: .landscapeRight)
        shout.showControls()
        shout.press(shout.share)
        XCTAssertTrue(shout.waitForExport(expanded: true))
        XCTAssertEqual(shout.sendInMessages.label, "Send in iMessage")
        shout.press(shout.sendInMessages)

        XCTAssertTrue(shout.waitUntilGone(), "the shout leaves first")
        let composer = app.descendants(matching: .any).matching(identifier: "debug.fakeComposer").firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "the composer comes up over Editing")
        XCTAssertTrue(shout.waitUntilSettledInEditing())
        let window = app.windows.firstMatch.frame
        let size = "\(Int(window.height * 3))x\(Int(window.width * 3))"
        XCTAssertEqual(composer.value as? String, "Silent Shout.png \(size)", "the sign as it was on screen, landscape, at 3x")
        XCTAssertFalse(editing.textField.value(forKey: "hasKeyboardFocus") as? Bool ?? false, "Editing does not have the keyboard under the composer")

        app.buttons["debug.fakeComposer.cancel"].tap()
        XCTAssertTrue(editing.waitUntilGone(composer))
        XCTAssertTrue(editing.waitForFocus(), "back in Editing with the keyboard up")
        XCTAssertTrue(editing.waitForField("Over here"))
        XCTAssertFalse(shout.text.exists, "and no shout")
    }
}
