import XCTest

/// Queries for the shout on the stage. Identifiers match `ShoutAccessibilityID` in the app.
///
/// The interface is portrait for the app's whole life; the sign and its controls are drawn
/// turned inside it. Element frames are therefore portrait-screen rectangles, and a tap on an
/// element lands where the turned control is drawn, which is what proves the accessibility
/// frames are right.
@MainActor
struct ShoutScreen {
    let app: XCUIApplication

    /// The whole sign as one element: label is the message, value is "Scrolling" while the
    /// marquee moves, empty otherwise. It exists only while the shout is up.
    var text: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "shout.text").firstMatch
    }
    var back: XCUIElement { app.buttons["shout.back"] }
    var doubleBack: XCUIElement { app.buttons["shout.doubleBack"] }
    /// The export button, which expands into the two labelled export buttons.
    var share: XCUIElement { app.buttons["shout.share"] }
    var saveToCameraRoll: XCUIElement { app.buttons["shout.saveToCameraRoll"] }
    var sendInMessages: XCUIElement { app.buttons["shout.sendInMessages"] }

    /// "Saved to Photos", shown briefly after a save.
    var savedNote: XCUIElement { app.descendants(matching: .any).matching(identifier: "shout.saved").firstMatch }

    // The app's own state (`ShoutStateProbe`, DEBUG; every `optionsApp` launch adds it).

    /// "<orientation> <phase>": the orientation the app last received, then `shouting`,
    /// `leaving` or `editing` (the card settled).
    var state: XCUIElement { probe("debug.shoutState") }
    /// "presented" once the sign is up and still, "presenting" while it moves, "none" in Editing.
    var presentation: XCUIElement { probe("debug.shoutPresented") }
    /// The side the sign faces: "landscapeLeft", "landscapeRight" or "none".
    var side: XCUIElement { probe("debug.shoutSide") }

    private func probe(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Waits until the app has received `orientation` (named as the app names it: `portrait`,
    /// `landscapeLeft`, `landscapeRight`), then returns what it reported: the orientation and
    /// the phase. Nil if it never saw that orientation.
    func stateAfterTurning(to orientation: String, timeout: TimeInterval = 5) -> String? {
        let seen = NSPredicate(format: "value BEGINSWITH %@", orientation + " ")
        guard wait(for: seen, on: state, timeout: timeout) else { return nil }
        return state.value as? String
    }

    /// Waits until the shout is up showing `message`.
    @discardableResult
    func waitForShout(_ message: String, timeout: TimeInterval = 10) -> Bool {
        wait(for: NSPredicate(format: "exists == true AND label == %@", message), on: text, timeout: timeout)
    }

    @discardableResult
    func waitForValue(_ value: String, timeout: TimeInterval = 5) -> Bool {
        wait(for: NSPredicate(format: "value == %@", value), on: text, timeout: timeout)
    }

    /// Waits until the sign is up and still (its move or half turn has finished).
    @discardableResult
    func waitUntilPresented(timeout: TimeInterval = 10) -> Bool {
        wait(for: NSPredicate(format: "value == %@", "presented"), on: presentation, timeout: timeout)
    }

    /// Waits until the sign faces `side` and is still.
    @discardableResult
    func waitForSide(_ side: String, timeout: TimeInterval = 10) -> Bool {
        wait(for: NSPredicate(format: "value == %@", side), on: self.side, timeout: timeout)
            && waitUntilPresented(timeout: timeout)
    }

    /// Waits until the card has settled back in Editing.
    @discardableResult
    func waitUntilSettledInEditing(timeout: TimeInterval = 10) -> Bool {
        wait(for: NSPredicate(format: "value ENDSWITH %@", " editing"), on: state, timeout: timeout)
    }

    /// The controls are in the view tree only while they show.
    @discardableResult
    func waitForControls(visible: Bool, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "exists == %@", NSNumber(value: visible))
        return wait(for: predicate, on: back, timeout: timeout)
            && wait(for: predicate, on: doubleBack, timeout: timeout)
    }

    /// Whether the export button has expanded into the labelled buttons.
    @discardableResult
    func waitForExport(expanded: Bool, timeout: TimeInterval = 5) -> Bool {
        let shown = NSPredicate(format: "exists == true")
        let gone = NSPredicate(format: "exists == false")
        return wait(for: expanded ? shown : gone, on: saveToCameraRoll, timeout: timeout)
            && wait(for: expanded ? gone : shown, on: share, timeout: timeout)
    }

    /// Taps the middle of the sign (away from the controls) and waits for the controls. Waits
    /// for the sign to be up and still first, so the picture is settled for anything after.
    func showControls(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitUntilPresented(), "the sign is up", file: file, line: line)
        tapSign()
        XCTAssertTrue(waitForControls(visible: true), "a tap shows the controls", file: file, line: line)
    }

    /// A real touch in the middle of the sign (away from the controls at its edge). Not
    /// `text.tap()`: the sign is one full-screen element, and XCUITest picks its own point on it,
    /// outside anything it thinks lies in front (a full-size layout container does, in its
    /// view), which lands on the status bar or the home indicator.
    func tapSign() {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Taps a control with a real touch at the centre of its accessibility frame. The control
    /// is drawn turned, so a touch there that works shows the frame is where the control
    /// appears. (`XCUIElement.tap()` is not used: XCUITest's own hit test reports turned SwiftUI
    /// controls as not hittable and would fall back to an accessibility activation, which proves
    /// nothing about where the control is.)
    func press(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(button.exists, "\(button) is showing", file: file, line: line)
        let frame = button.frame
        XCTAssertTrue(app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY)), "\(button) is on screen", file: file, line: line)
        app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
            .tap()
    }

    @discardableResult
    func waitUntilGone(timeout: TimeInterval = 10) -> Bool {
        wait(for: NSPredicate(format: "exists == false"), on: text, timeout: timeout)
    }

    @discardableResult
    func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        wait(for: NSPredicate(format: "exists == false"), on: element, timeout: timeout)
    }

    private func wait(for predicate: NSPredicate, on element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
