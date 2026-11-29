import XCTest

/// A recording aid, not a test: drives one scenario on the stage while `make record` films the
/// simulator, so each transition can be looked at frame by frame. Skipped unless the run asks
/// for it, so the normal `make test-ui` suite neither runs it nor waits for it.
///
/// `make record SCENARIO=<name>` passes `TEST_RUNNER_RECORD_DIR=<abs dir>` and
/// `TEST_RUNNER_RECORD_SCENARIO=<name>` to xcodebuild, which hands the runner `RECORD_DIR` and
/// `RECORD_SCENARIO` (xcodebuild strips the prefix). The test and `scripts/record.sh` take
/// turns through files in that directory:
///
/// 1. the test sets the scene up (options, message typed) and writes `ready`;
/// 2. the script starts `simctl io recordVideo` and writes `recording` once frames are being
///    written;
/// 3. the test plays the scenario, appending a line to `marks.txt` at each step ("<name>
///    <seconds since 1970>"), waiting on the app's own state between steps, and writes `done`;
///    the script stops the recorder and cuts frames around each mark.
///
/// Scenarios: `turn` (turned on its side and back upright), `done-back` (Done, then the back
/// button), `half-turn` (one side to the other), `controls` (controls in, export expanded and
/// folded, controls out), `scroll` (scroll mode through a start and a leave), `reversal` (turned
/// back mid-move, twice), `marquee` (scroll mode held for 14 s, for CPU samples).
///
/// Options scenarios (M2): `options-launch` (launch to the settled Options screen),
/// `options-swipe` (each row swiped, the Background row onto and off the photo page),
/// `options-photo` (the print's menu and a photo arriving on it), `options-help` (help on and
/// off), `options-handoff` (Options to Editing and back, for a paper and for the photo),
/// `options-double-back` (the shout, double-back, landing on Options), `options-demos` (each
/// sizing demo for a full loop).
final class StageRecordingTests: XCTestCase {
    static let shortMessage = "Over here!"
    static let longMessage = "Happy birthday Sam! We are over here by the cake"

    private var dir: URL!

    @MainActor
    func testRecordScenario() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["RECORD_DIR"], !path.isEmpty, let scenario = environment["RECORD_SCENARIO"] else {
            throw XCTSkip("Recording aid: run with `make record SCENARIO=<name>`.")
        }
        dir = URL(fileURLWithPath: path, isDirectory: true)
        continueAfterFailure = false
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        if scenario.hasPrefix("options-") {
            try recordOptions(scenario)
            return
        }
        if scenario == "tour" {
            try recordTour()
            return
        }
        if scenario == "stills" {
            try recordStills()
            return
        }
        if scenario == "reduce-motion" {
            try recordReduceMotion()
            return
        }

        let scroll = scenario == "scroll" || scenario == "marquee"
        let app = XCUIApplication.optionsApp(font: scroll ? 1 : 0, texture: 0, lettering: scroll ? 1 : 0)
        app.launch()
        let editing = EditingScreen(app: app)
        editing.open()
        let message = scroll ? Self.longMessage : Self.shortMessage
        editing.textField.typeText(message)
        XCTAssertTrue(editing.waitForPreview(message))
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitUntilSettledInEditing())

        try write("ready")
        XCTAssertTrue(waitForFile("recording", timeout: 60), "the script started the recorder")
        // The first second of the recording is the still Editing screen, to compare against.
        hold(1)

        switch scenario {
        case "turn":
            try turn(to: .landscapeLeft, mark: "start", shout: shout)
            hold(1)
            try turn(to: .portrait, mark: "leave", shout: shout)
            XCTAssertTrue(editing.waitForFocus())
        case "done-back":
            try mark("start")
            editing.textField.typeText("\n")
            quiet()
            XCTAssertTrue(shout.waitUntilPresented())
            hold(1)
            shout.tapSign()
            quiet()
            XCTAssertTrue(shout.waitForControls(visible: true))
            hold(0.6)
            try mark("leave")
            shout.press(shout.back)
            quiet()
            XCTAssertTrue(shout.waitUntilSettledInEditing())
            XCTAssertTrue(editing.waitForFocus())
        case "half-turn":
            try turn(to: .landscapeLeft, mark: "start", shout: shout)
            hold(1)
            try mark("half-turn")
            XCUIDevice.shared.orientation = .landscapeRight
            quiet()
            XCTAssertTrue(shout.waitForSide("landscapeRight"))
            hold(1)
            try mark("half-turn-back")
            XCUIDevice.shared.orientation = .landscapeLeft
            quiet()
            XCTAssertTrue(shout.waitForSide("landscapeLeft"))
        case "controls":
            try turn(to: .landscapeRight, mark: "start", shout: shout)
            hold(0.6)
            try mark("controls-in")
            shout.tapSign()
            quiet()
            XCTAssertTrue(shout.waitForControls(visible: true))
            hold(0.8)
            try mark("export-expand")
            shout.press(shout.share)
            quiet()
            XCTAssertTrue(shout.waitForExport(expanded: true))
            hold(0.8)
            try mark("export-collapse")
            shout.tapSign()
            quiet()
            XCTAssertTrue(shout.waitForExport(expanded: false))
            hold(0.8)
            try mark("controls-out")
            shout.tapSign()
            quiet()
            XCTAssertTrue(shout.waitForControls(visible: false))
        case "scroll":
            try turn(to: .landscapeLeft, mark: "start", shout: shout)
            hold(2.5)
            try turn(to: .portrait, mark: "leave", shout: shout)
            XCTAssertTrue(editing.waitForFocus())
        case "reversal":
            // Turned on its side and straight back: the leave catches the start mid-move.
            try mark("start")
            XCUIDevice.shared.orientation = .landscapeLeft
            hold(0.25) // so the turn back lands mid-move
            try mark("reverse")
            XCUIDevice.shared.orientation = .portrait
            quiet()
            XCTAssertTrue(shout.waitUntilSettledInEditing())
            XCTAssertTrue(editing.waitForFocus())
            hold(1)
            // Up, then down and straight up again: the start catches the leave mid-move.
            try turn(to: .landscapeLeft, mark: "start-2", shout: shout)
            hold(0.6)
            try mark("leave-2")
            XCUIDevice.shared.orientation = .portrait
            hold(0.25)
            try mark("reverse-2")
            XCUIDevice.shared.orientation = .landscapeLeft
            quiet()
            XCTAssertTrue(shout.waitForSide("landscapeLeft"))
        case "marquee":
            try turn(to: .landscapeLeft, mark: "start", shout: shout)
            XCTAssertTrue(shout.waitForValue("Scrolling"))
            try write("shouting")
            // A fixed hold is right here: this only keeps the marquee on screen for the camera
            // and the CPU samples. Nothing is asserted about what happens during it.
            hold(14)
        default:
            XCTFail("unknown scenario \(scenario)")
        }
        hold(1)
        try write("done")
        app.terminate()
    }

    // MARK: Options scenarios

    @MainActor
    private func recordOptions(_ scenario: String) throws {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments.append("-UITestPhotoFixture")
        let options = OptionsScreen(app: app)
        if scenario == "options-launch" {
            try write("ready")
            XCTAssertTrue(waitForFile("recording", timeout: 60), "the script started the recorder")
            hold(1)
            try mark("launch")
            app.launch()
            XCTAssertTrue(options.carousel("font").waitForExistence(timeout: 30))
            quiet()
            XCTAssertTrue(options.waitForScreen("options"))
            hold(1)
            try write("done")
            app.terminate()
            return
        }
        app.launch()
        XCTAssertTrue(options.carousel("font").waitForExistence(timeout: 30))
        XCTAssertTrue(options.waitForScreen("options"))

        switch scenario {
        case "options-handoff":
            // The text the card shows, typed before filming.
            let editing = EditingScreen(app: app)
            options.nextButton.tap()
            XCTAssertTrue(editing.waitForFocus())
            editing.textField.typeText(Self.shortMessage)
            editing.backButton.tap()
            XCTAssertTrue(options.waitForScreen("options"))
        case "options-double-back":
            let editing = EditingScreen(app: app)
            options.nextButton.tap()
            XCTAssertTrue(editing.waitForFocus())
            editing.textField.typeText(Self.shortMessage)
            editing.textField.typeText("\n")
            let shout = ShoutScreen(app: app)
            shout.showControls()
        default:
            break
        }

        try write("ready")
        XCTAssertTrue(waitForFile("recording", timeout: 60), "the script started the recorder")
        hold(1)

        switch scenario {
        case "options-swipe":
            try swipe(options, "font", left: true, mark: "font-left")
            try swipe(options, "font", left: false, mark: "font-right")
            try swipe(options, "lettering", left: true, mark: "lettering-left")
            for step in 1...3 {
                try swipe(options, "texture", left: true, mark: "texture-left-\(step)")
            }
            try swipe(options, "texture", left: false, mark: "texture-off-photo")
        case "options-photo":
            for _ in 1...3 { options.carousel("texture").swipeLeft(); quiet() }
            XCTAssertTrue(options.waitForValue("No photo", of: "texture"))
            try mark("menu")
            options.photoPrint.tap()
            quiet()
            XCTAssertTrue(options.choosePhoto.waitForExistence(timeout: 5))
            hold(0.5)
            try mark("choose")
            options.choosePhoto.tap()
            quiet()
            XCTAssertTrue(options.waitForValue("Photo", of: "texture"))
        case "options-help":
            try mark("help-on")
            options.helpButton.tap()
            quiet()
            XCTAssertTrue(options.bubble("lettering").exists)
            hold(1)
            try mark("help-off")
            options.helpButton.tap()
            quiet()
            XCTAssertFalse(options.bubble("lettering").exists)
        case "options-handoff":
            let editing = EditingScreen(app: app)
            try mark("next")
            options.nextButton.tap()
            quiet()
            XCTAssertTrue(options.waitForScreen("editing"))
            hold(1)
            try mark("back")
            editing.backButton.tap()
            quiet()
            XCTAssertTrue(options.waitForScreen("options"))
            // The photo: onto the photo page, choose the photo, then the same there and back.
            for _ in 1...3 { options.carousel("texture").swipeLeft(); quiet() }
            options.photoPrint.tap()
            XCTAssertTrue(options.choosePhoto.waitForExistence(timeout: 5))
            options.choosePhoto.tap()
            XCTAssertTrue(options.waitForValue("Photo", of: "texture"))
            hold(1)
            try mark("next-photo")
            options.nextButton.tap()
            quiet()
            XCTAssertTrue(options.waitForScreen("editing"))
            hold(1)
            try mark("back-photo")
            editing.backButton.tap()
            quiet()
            XCTAssertTrue(options.waitForScreen("options"))
        case "options-blank":
            // The row resting on the blank print: Next uses the paper still selected.
            let editing = EditingScreen(app: app)
            for _ in 1...3 { options.carousel("texture").swipeLeft(); quiet() }
            XCTAssertTrue(options.waitForValue("No photo", of: "texture"))
            try mark("next-blank")
            options.nextButton.tap()
            quiet()
            XCTAssertTrue(options.waitForScreen("editing"))
            hold(0.5)
            try mark("back-blank")
            editing.backButton.tap()
            quiet()
            XCTAssertTrue(options.waitForScreen("options"))
        case "options-double-back":
            let shout = ShoutScreen(app: app)
            try mark("double-back")
            shout.press(shout.doubleBack)
            quiet()
            hold(1)
            XCTAssertTrue(options.waitForScreen("options"))
        case "options-demos":
            // Holding for the camera: a full loop of each demo.
            hold(5.5)
            try mark("to-scroll")
            options.carousel("lettering").swipeLeft()
            quiet()
            XCTAssertTrue(options.waitForValue("Scroll your note", of: "lettering"))
            hold(5)
        default:
            XCTFail("unknown scenario \(scenario)")
        }
        hold(1)
        try write("done")
        app.terminate()
    }

    /// The whole app end to end (M3): launch, Options (each row, the photo page and its menu,
    /// help), Next, typing, the shout by turning (controls, export, save, a half turn, upright),
    /// by Done (back), Next again, the shout and double-back, and a relaunch.
    @MainActor
    private func recordTour() throws {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments += ["-UITestPhotoFixture", "-UITestPhotoSaver", "saved"]
        let options = OptionsScreen(app: app)
        let editing = EditingScreen(app: app)
        let shout = ShoutScreen(app: app)
        try write("ready")
        XCTAssertTrue(waitForFile("recording", timeout: 60), "the script started the recorder")
        hold(1)
        try mark("launch")
        app.launch()
        XCTAssertTrue(options.carousel("font").waitForExistence(timeout: 30))
        quiet()
        XCTAssertTrue(options.waitForScreen("options"))
        try swipe(options, "font", left: true, mark: "font-left")
        try swipe(options, "font", left: false, mark: "font-right")
        try swipe(options, "lettering", left: true, mark: "lettering-left")
        try swipe(options, "lettering", left: false, mark: "lettering-right")
        for step in 1...3 { try swipe(options, "texture", left: true, mark: "texture-left-\(step)") }
        XCTAssertTrue(options.waitForValue("No photo", of: "texture"))
        try mark("photo-menu")
        options.photoPrint.tap()
        quiet()
        XCTAssertTrue(options.choosePhoto.waitForExistence(timeout: 5))
        try mark("photo-menu-close")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        quiet()
        for step in 1...3 { try swipe(options, "texture", left: false, mark: "texture-right-\(step)") }
        XCTAssertTrue(options.waitForValue("Notecard", of: "texture"))
        try mark("help-on")
        options.helpButton.tap()
        quiet()
        try mark("help-off")
        options.helpButton.tap()
        quiet()
        try mark("next")
        options.nextButton.tap()
        quiet()
        XCTAssertTrue(editing.waitForFocus())
        try mark("type")
        editing.textField.typeText(Self.shortMessage)
        quiet()
        XCTAssertTrue(editing.waitForPreview(Self.shortMessage))
        try turn(to: .landscapeLeft, mark: "turn", shout: shout)
        try mark("controls")
        shout.tapSign()
        quiet()
        XCTAssertTrue(shout.waitForControls(visible: true))
        try mark("export")
        shout.press(shout.share)
        quiet()
        XCTAssertTrue(shout.waitForExport(expanded: true))
        try mark("save")
        shout.press(shout.saveToCameraRoll)
        // The note comes and goes by itself (ShoutExportTests checks it); held for the camera.
        hold(3.5)
        try mark("half-turn")
        XCUIDevice.shared.orientation = .landscapeRight
        quiet()
        XCTAssertTrue(shout.waitForSide("landscapeRight"))
        try turn(to: .portrait, mark: "upright", shout: shout)
        XCTAssertTrue(editing.waitForFocus())
        try mark("done")
        editing.textField.typeText("\n")
        quiet()
        XCTAssertTrue(shout.waitUntilPresented())
        try mark("controls-2")
        shout.tapSign()
        quiet()
        XCTAssertTrue(shout.waitForControls(visible: true))
        try mark("back")
        shout.press(shout.back)
        quiet()
        XCTAssertTrue(shout.waitUntilSettledInEditing())
        XCTAssertTrue(editing.waitForFocus())
        try mark("to-options")
        editing.backButton.tap()
        quiet()
        XCTAssertTrue(options.waitForScreen("options"))
        try mark("next-2")
        options.nextButton.tap()
        quiet()
        XCTAssertTrue(editing.waitForFocus())
        try turn(to: .landscapeRight, mark: "turn-2", shout: shout)
        shout.tapSign()
        quiet()
        XCTAssertTrue(shout.waitForControls(visible: true))
        try mark("double-back")
        shout.press(shout.doubleBack)
        quiet()
        XCTAssertTrue(options.waitForScreen("options"))
        XCUIDevice.shared.orientation = .portrait
        hold(1)
        app.terminate()
        try mark("relaunch")
        app.launchArguments.removeAll { $0 == "-UITestResetSettings" }
        app.launch()
        XCTAssertTrue(options.carousel("font").waitForExistence(timeout: 30))
        quiet()
        XCTAssertTrue(options.waitForScreen("options"))
        hold(1)
        try write("done")
        app.terminate()
    }

    /// Full-size stills of every screen at rest, written straight to the recording folder as
    /// `still-<name>.png` (for the design review and docs/modernize/screenshots).
    @MainActor
    private func recordStills() throws {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments += ["-UITestPhotoFixture", "-UITestPhotoSaver", "saved"]
        let options = OptionsScreen(app: app)
        let editing = EditingScreen(app: app)
        let shout = ShoutScreen(app: app)
        func still(_ name: String) throws {
            hold(1.2)
            try app.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("still-\(name).png"))
        }
        try write("ready")
        XCTAssertTrue(waitForFile("recording", timeout: 60), "the script started the recorder")
        app.launch()
        XCTAssertTrue(options.waitForScreen("options"))
        try still("options")
        options.helpButton.tap()
        try still("options-help")
        options.helpButton.tap()
        options.carousel("font").swipeLeft()
        options.carousel("texture").swipeLeft()
        options.carousel("lettering").swipeLeft()
        try still("options-marker-whiteboard-scroll")
        options.carousel("font").swipeLeft()
        options.carousel("texture").swipeLeft()
        try still("options-keyboard-cardboard")
        options.carousel("texture").swipeLeft()
        XCTAssertTrue(options.waitForValue("No photo", of: "texture"))
        try still("options-print-blank")
        options.photoPrint.tap()
        XCTAssertTrue(options.choosePhoto.waitForExistence(timeout: 5))
        try still("options-print-menu")
        options.choosePhoto.tap()
        XCTAssertTrue(options.waitForValue("Photo", of: "texture"))
        try still("options-print-photo")
        options.carousel("texture").swipeRight()
        options.carousel("texture").swipeRight()
        options.carousel("texture").swipeRight()
        options.carousel("font").swipeRight()
        options.carousel("font").swipeRight()
        options.carousel("lettering").swipeRight()
        XCTAssertTrue(options.waitForValue("Notecard", of: "texture"))
        options.nextButton.tap()
        XCTAssertTrue(editing.waitForFocus())
        try still("editing-empty")
        editing.textField.typeText(Self.shortMessage)
        try still("editing-short")
        editing.clearButton.tap()
        editing.textField.typeText(Self.longMessage)
        try still("editing-long")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(shout.waitUntilPresented())
        try still("shout-left-fit")
        shout.tapSign()
        XCTAssertTrue(shout.waitForControls(visible: true))
        try still("shout-left-controls")
        shout.press(shout.share)
        XCTAssertTrue(shout.waitForExport(expanded: true))
        try still("shout-left-export")
        shout.press(shout.saveToCameraRoll)
        hold(0.3)
        try app.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("still-shout-saved.png"))
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(shout.waitForSide("landscapeRight"))
        hold(2.5)
        // The controls stay up through a half turn.
        XCTAssertTrue(shout.waitForControls(visible: true))
        try still("shout-right-controls")
        shout.tapSign()
        XCTAssertTrue(shout.waitForControls(visible: false))
        try still("shout-right-fit")
        app.terminate()
        XCUIDevice.shared.orientation = .portrait

        // Scroll mode, and the denial alert.
        let scroll = XCUIApplication.optionsApp(font: 1, texture: 0, lettering: 1)
        scroll.launchArguments += ["-UITestPhotoSaver", "denied"]
        scroll.launch()
        let scrollEditing = EditingScreen(app: scroll)
        scrollEditing.open()
        scrollEditing.textField.typeText(Self.longMessage)
        try appStill(scroll, "editing-scroll")
        XCUIDevice.shared.orientation = .landscapeLeft
        let scrollShout = ShoutScreen(app: scroll)
        XCTAssertTrue(scrollShout.waitUntilPresented())
        hold(2)
        try appStill(scroll, "shout-scroll")
        scrollShout.tapSign()
        XCTAssertTrue(scrollShout.waitForControls(visible: true))
        scrollShout.press(scrollShout.share)
        XCTAssertTrue(scrollShout.waitForExport(expanded: true))
        scrollShout.press(scrollShout.saveToCameraRoll)
        XCTAssertTrue(scroll.alerts.firstMatch.waitForExistence(timeout: 5))
        try appStill(scroll, "shout-denied")
        scroll.alerts.buttons["OK"].tap()
        try write("done")
        scroll.terminate()
    }

    @MainActor
    private func appStill(_ app: XCUIApplication, _ name: String) throws {
        hold(1.2)
        try app.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("still-\(name).png"))
    }

    /// The same journey with Reduce Motion (`-UITestReduceMotion`): every move a short fade.
    @MainActor
    private func recordReduceMotion() throws {
        let app = XCUIApplication.optionsApp(reset: true)
        app.launchArguments += ["-UITestReduceMotion", "-UITestPhotoFixture"]
        let options = OptionsScreen(app: app)
        let editing = EditingScreen(app: app)
        let shout = ShoutScreen(app: app)
        app.launch()
        XCTAssertTrue(options.waitForScreen("options"))
        try write("ready")
        XCTAssertTrue(waitForFile("recording", timeout: 60), "the script started the recorder")
        hold(1)
        try swipe(options, "texture", left: true, mark: "texture-left")
        try mark("help-on")
        options.helpButton.tap()
        quiet()
        try mark("help-off")
        options.helpButton.tap()
        quiet()
        try mark("next")
        options.nextButton.tap()
        quiet()
        XCTAssertTrue(editing.waitForFocus())
        editing.textField.typeText(Self.shortMessage)
        quiet()
        try turn(to: .landscapeLeft, mark: "turn", shout: shout)
        try mark("half-turn")
        XCUIDevice.shared.orientation = .landscapeRight
        quiet()
        XCTAssertTrue(shout.waitForSide("landscapeRight"))
        try mark("controls")
        shout.tapSign()
        quiet()
        XCTAssertTrue(shout.waitForControls(visible: true))
        try mark("back")
        shout.press(shout.back)
        quiet()
        XCTAssertTrue(shout.waitUntilSettledInEditing())
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(editing.waitForFocus())
        try mark("done")
        editing.textField.typeText("\n")
        quiet()
        XCTAssertTrue(shout.waitUntilPresented())
        shout.tapSign()
        quiet()
        XCTAssertTrue(shout.waitForControls(visible: true))
        try mark("double-back")
        shout.press(shout.doubleBack)
        quiet()
        XCTAssertTrue(options.waitForScreen("options"))
        hold(1)
        try write("done")
        app.terminate()
    }

    @MainActor
    private func swipe(_ options: OptionsScreen, _ key: String, left: Bool, mark name: String) throws {
        try mark(name)
        if left { options.carousel(key).swipeLeft() } else { options.carousel(key).swipeRight() }
        quiet()
        hold(0.3)
    }

    /// Turns the phone and waits until the stage has settled where that turn takes it.
    @MainActor
    private func turn(to orientation: UIDeviceOrientation, mark name: String, shout: ShoutScreen) throws {
        try mark(name)
        XCUIDevice.shared.orientation = orientation
        quiet()
        if orientation == .portrait {
            XCTAssertTrue(shout.waitUntilSettledInEditing())
        } else {
            XCTAssertTrue(shout.waitUntilPresented())
        }
    }

    /// After an action, no queries for a moment: XCUITest's queries snapshot the app's
    /// accessibility tree on its main thread, which would stall the move being filmed (nothing
    /// does that on a phone). The state is checked afterwards.
    private func quiet() {
        hold(1.5)
    }

    /// Holding still for the camera only; nothing is asserted about what happens meanwhile.
    private func hold(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func mark(_ name: String) throws {
        let line = String(format: "%@ %.3f\n", name, Date().timeIntervalSince1970)
        let url = dir.appendingPathComponent("marks.txt")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try handle.close()
        } else {
            try Data(line.utf8).write(to: url)
        }
    }

    private func write(_ name: String) throws {
        try Data(name.utf8).write(to: dir.appendingPathComponent(name))
    }

    private func waitForFile(_ name: String, timeout: TimeInterval) -> Bool {
        let file = dir.appendingPathComponent(name).path
        let predicate = NSPredicate { _, _ in FileManager.default.fileExists(atPath: file) }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
