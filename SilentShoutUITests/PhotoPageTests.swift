import XCTest

/// The photo background: the Background row's fourth page, a print with a menu (M2).
/// `-UITestPhotoFixture` makes "Choose Photo" use a picture the app draws itself (a blue
/// gradient) instead of opening the system photo picker, which a test cannot drive reliably;
/// everything after the pick (orientation fix, downscale, storing, drawing) is the real path.
/// The fixture is blue everywhere, so the tests read pixels off screenshots to see which
/// background is drawn.
final class PhotoPageTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func fixtureApp(reset: Bool) -> XCUIApplication {
        let app = XCUIApplication.optionsApp(reset: reset)
        app.launchArguments.append("-UITestPhotoFixture")
        return app
    }

    /// Swipes the Background row left until its value is `value` (the photo page reads "Photo"
    /// or "No photo").
    @MainActor
    private func swipeTexture(_ options: OptionsScreen, leftUntil value: String, file: StaticString = #filePath, line: UInt = #line) {
        let texture = options.carousel("texture")
        var swipes = 0
        while options.value(of: "texture") != value {
            swipes += 1
            guard swipes <= 4 else {
                XCTFail("the row never reached \(value)", file: file, line: line)
                return
            }
            let before = options.value(of: "texture")
            texture.swipeLeft()
            let moved = NSPredicate(format: "value != %@", before ?? "")
            XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: moved, object: texture)], timeout: 5), .completed,
                           "the Background row moved", file: file, line: line)
        }
    }

    /// Waits until `element` can take a tap where it is (on screen, not covered).
    @MainActor
    private func waitForHittable(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Waits until a screenshot satisfies `condition`. Polls by state; no fixed delay.
    @MainActor
    private func waitForPixels(_ app: XCUIApplication, timeout: TimeInterval = 10, _ condition: @escaping @MainActor (PixelProbe) -> Bool) -> Bool {
        let predicate = NSPredicate { _, _ in
            MainActor.assumeIsolated { condition(PixelProbe(app: app)) }
        }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The preview card's top-left corner (the text is centred, so the corner is background).
    @MainActor
    private static func previewCornerIsFixture(_ editing: EditingScreen, _ probe: PixelProbe) -> Bool {
        let frame = editing.preview.frame
        return PixelProbe.isFixtureBlue(probe.color(atPoint: CGPoint(x: frame.minX + 10, y: frame.minY + 10)))
    }

    /// The print's centre: blue once the photo is on it.
    @MainActor
    private static func printIsFixture(_ options: OptionsScreen, _ probe: PixelProbe) -> Bool {
        let frame = options.photoPrint.frame
        return PixelProbe.isFixtureBlue(probe.color(atPoint: CGPoint(x: frame.midX, y: frame.midY)))
    }

    /// Editing from Options, and back, checking what the card is drawn on.
    @MainActor
    private func checkPreview(_ app: XCUIApplication, isPhoto: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let options = OptionsScreen(app: app)
        let editing = EditingScreen(app: app)
        options.nextButton.tap()
        XCTAssertTrue(options.waitForScreen("editing"), file: file, line: line)
        XCTAssertTrue(editing.waitForFocus(), file: file, line: line)
        XCTAssertTrue(waitForPixels(app) { Self.previewCornerIsFixture(editing, $0) == isPhoto },
                      isPhoto ? "the card shows the photo" : "the card is on paper", file: file, line: line)
        editing.backButton.tap()
        XCTAssertTrue(options.waitForScreen("options"), file: file, line: line)
    }

    /// The blank print keeps the paper; choosing a photo through the menu makes it the
    /// background of the card and the sign; after a relaunch the row rests on the print.
    @MainActor
    func testChosenPhotoIsTheBackgroundAndSurvivesRelaunch() {
        XCUIDevice.shared.orientation = .portrait
        let app = fixtureApp(reset: true)
        app.launch()
        let options = OptionsScreen(app: app)
        XCTAssertTrue(options.carousel("texture").waitForExistence(timeout: 30))
        options.carousel("texture").swipeLeft()
        XCTAssertTrue(options.waitForValue("Whiteboard", of: "texture"))
        swipeTexture(options, leftUntil: "No photo")

        // Resting on the blank print leaves the previous paper as the background.
        XCTAssertTrue(waitForHittable(options.photoPrint), "the print is on screen")
        XCTAssertEqual(options.photoPrint.label, "Background Photo")
        checkPreview(app, isPhoto: false)
        XCTAssertEqual(options.value(of: "texture"), "No photo", "the row is still on the print")

        options.photoPrint.tap()
        XCTAssertTrue(options.choosePhoto.waitForExistence(timeout: 5))
        XCTAssertFalse(options.removePhoto.exists, "nothing to remove yet")
        // "Take Photo" depends on the device: this simulator may report a camera, so it is not checked.
        options.choosePhoto.tap()
        XCTAssertTrue(options.waitForValue("Photo", of: "texture"), "the photo is the background")
        XCTAssertTrue(waitForPixels(app) { Self.printIsFixture(options, $0) }, "the photo arrived on the print")

        // The card and the sign are drawn on it.
        let editing = EditingScreen(app: app)
        options.nextButton.tap()
        XCTAssertTrue(editing.waitForFocus())
        editing.textField.typeText("Hi")
        XCTAssertTrue(editing.waitForPreview("Hi"))
        XCTAssertTrue(waitForPixels(app) { Self.previewCornerIsFixture(editing, $0) }, "the preview shows the photo")
        editing.textField.typeText("\n")
        let shout = ShoutScreen(app: app)
        XCTAssertTrue(shout.waitForShout("Hi"))
        XCTAssertTrue(waitForPixels(app) { $0.shoutEdgesAreFixture() }, "the shout shows the photo")

        // After a relaunch (no fixture needed: the photo is stored) the row rests on the print.
        app.terminate()
        let relaunched = XCUIApplication.optionsApp(reset: false)
        relaunched.launch()
        let again = OptionsScreen(app: relaunched)
        XCTAssertTrue(again.carousel("texture").waitForExistence(timeout: 30))
        XCTAssertTrue(again.waitForValue("Photo", of: "texture"))
        XCTAssertTrue(waitForHittable(again.photoPrint), "the row rests on page four")
        XCTAssertTrue(waitForPixels(relaunched) { Self.printIsFixture(again, $0) })
        let editingAgain = EditingScreen(app: relaunched)
        editingAgain.open()
        XCTAssertTrue(editingAgain.waitForPreview("Hi"))
        XCTAssertTrue(waitForPixels(relaunched) { Self.previewCornerIsFixture(editingAgain, $0) })
    }

    /// Swiping to a paper switches back to it and keeps the photo; resting on the print again
    /// brings it back; Remove Photo deletes it, the row returns to the paper, and the menu no
    /// longer offers it.
    @MainActor
    func testSwipingAwayAndRemovingThePhoto() {
        XCUIDevice.shared.orientation = .portrait
        let app = fixtureApp(reset: true)
        app.launch()
        let options = OptionsScreen(app: app)
        XCTAssertTrue(options.carousel("texture").waitForExistence(timeout: 30))
        swipeTexture(options, leftUntil: "No photo")
        options.photoPrint.tap()
        XCTAssertTrue(options.choosePhoto.waitForExistence(timeout: 5))
        options.choosePhoto.tap()
        XCTAssertTrue(options.waitForValue("Photo", of: "texture"))

        options.carousel("texture").swipeRight()
        XCTAssertTrue(options.waitForValue("Cardboard", of: "texture"), "a swipe back chooses the cardboard")
        checkPreview(app, isPhoto: false)

        options.carousel("texture").swipeLeft()
        XCTAssertTrue(options.waitForValue("Photo", of: "texture"), "the stored photo comes back on its page")
        checkPreview(app, isPhoto: true)

        XCTAssertTrue(waitForHittable(options.photoPrint))
        options.photoPrint.tap()
        XCTAssertTrue(options.removePhoto.waitForExistence(timeout: 5))
        options.removePhoto.tap()
        XCTAssertTrue(options.waitForValue("Cardboard", of: "texture"), "back to the last paper")
        checkPreview(app, isPhoto: false)

        swipeTexture(options, leftUntil: "No photo")
        XCTAssertTrue(waitForPixels(app) { !Self.printIsFixture(options, $0) }, "the print is blank again")
        options.photoPrint.tap()
        XCTAssertTrue(options.choosePhoto.waitForExistence(timeout: 5))
        XCTAssertFalse(options.removePhoto.exists, "nothing to remove")
    }

    /// Pictures for the docs: the blank print, its menu, the photo on it, the card on the photo.
    @MainActor
    func testPhotoPageScreenshots() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        let app = fixtureApp(reset: true)
        app.launch()
        let options = OptionsScreen(app: app)
        XCTAssertTrue(options.carousel("texture").waitForExistence(timeout: 30))
        swipeTexture(options, leftUntil: "No photo")
        attach("options-photo-blank")
        options.photoPrint.tap()
        XCTAssertTrue(options.choosePhoto.waitForExistence(timeout: 5))
        attach("options-photo-menu")
        options.choosePhoto.tap()
        XCTAssertTrue(options.waitForValue("Photo", of: "texture"))
        XCTAssertTrue(waitForPixels(app) { Self.printIsFixture(options, $0) })
        attach("options-photo")

        let editing = EditingScreen(app: app)
        options.nextButton.tap()
        XCTAssertTrue(editing.waitForFocus())
        editing.textField.typeText("Welcome home!")
        XCTAssertTrue(editing.waitForPreview("Welcome home!"))
        XCTAssertTrue(waitForPixels(app) { Self.previewCornerIsFixture(editing, $0) })
        attach("editing-photo")
    }

    @MainActor
    private func attach(_ name: String) {
        sleep(1) // pictures only: let the motion settle; no assertion depends on it
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
