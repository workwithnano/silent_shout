import CoreGraphics
import Testing
@testable import SilentShout

/// The stage's geometry (`StageLayout`) at the widths that matter: 375 pt (iPhone SE and 13
/// mini), 402 pt (iPhone 17 Pro) and 440 pt (iPhone 17 Pro Max), with their real portrait safe
/// areas and the text bar's top while the keyboard is up.
@Suite("Stage layout")
struct StageLayoutTests {
    struct Phone: CustomTestStringConvertible, Sendable {
        let name: String
        let screen: CGSize
        let safeArea: StageInsets
        let barTop: CGFloat
        var testDescription: String { name }
    }

    static let phones: [Phone] = [
        Phone(name: "iPhone SE 375x667", screen: CGSize(width: 375, height: 667),
              safeArea: StageInsets(top: 20, left: 0, bottom: 0, right: 0), barTop: 667 - 260 - 8 - 44),
        Phone(name: "iPhone 13 mini 375x812", screen: CGSize(width: 375, height: 812),
              safeArea: StageInsets(top: 50, left: 0, bottom: 34, right: 0), barTop: 812 - 291 - 8 - 44),
        Phone(name: "iPhone 17 Pro 402x874", screen: CGSize(width: 402, height: 874),
              safeArea: StageInsets(top: 62, left: 0, bottom: 34, right: 0), barTop: 874 - 336 - 8 - 44),
        Phone(name: "iPhone 17 Pro Max 440x956", screen: CGSize(width: 440, height: 956),
              safeArea: StageInsets(top: 62, left: 0, bottom: 34, right: 0), barTop: 956 - 346 - 8 - 44),
    ]

    private func layout(_ phone: Phone) -> StageLayout {
        StageLayout(screen: phone.screen, safeArea: phone.safeArea, barTop: phone.barTop)
    }

    @Test(arguments: phones)
    func theSignIsTheScreenOnItsSide(phone: Phone) {
        let layout = layout(phone)
        #expect(layout.signSize == CGSize(width: phone.screen.height, height: phone.screen.width))
        // The card's window is the 3:2 canvas, as tall as the sign, centred.
        let window = layout.cardWindow
        #expect(abs(window.width / window.height - 1.5) < 1e-9)
        #expect(abs(window.height - layout.signSize.height) < 1e-9)
        #expect(abs(window.midX - layout.signSize.width / 2) < 1e-9)
    }

    @Test(arguments: phones)
    func theCardFitsBetweenTheSafeAreaAndTheBar(phone: Phone) {
        let layout = layout(phone)
        let card = layout.cardFrame
        #expect(abs(card.width / card.height - 1.5) < 1e-9, "the card is the canvas, 3:2")
        #expect(card.minX >= StageLayout.cardMargin - 1e-9)
        #expect(card.maxX <= phone.screen.width - StageLayout.cardMargin + 1e-9)
        #expect(card.minY >= phone.safeArea.top + StageLayout.cardGap - 1e-9)
        #expect(card.maxY <= phone.barTop - StageLayout.cardGap + 1e-9)
        #expect(abs(card.midX - phone.screen.width / 2) < 1e-9)
        // On every one of these phones the width limits the card.
        #expect(abs(card.width - (phone.screen.width - 2 * StageLayout.cardMargin)) < 1e-9)
    }

    @Test(arguments: phones)
    func progressZeroIsTheCardAndOneIsTheWholeScreen(phone: Phone) {
        let layout = layout(phone)
        let card = layout.paper(progress: 0, rotationDegrees: 0)
        #expect(card.window == layout.cardWindow)
        #expect(abs(card.scale - layout.cardScale) < 1e-12)
        #expect(card.center == CGPoint(x: layout.cardFrame.midX, y: layout.cardFrame.midY))
        #expect(rectsEqual(layout.unturnedFrame(progress: 0), layout.cardFrame))

        for side in SignSide.allCases {
            let sign = layout.paper(progress: 1, rotationDegrees: side.rotationDegrees)
            #expect(sign.scale == 1)
            #expect(sign.center == layout.screenCenter)
            #expect(sign.window == CGRect(origin: .zero, size: layout.signSize))
            // Turned a quarter turn, the whole sign covers exactly the screen.
            let covered = layout.screenRect(fromSign: sign.window, side: side)
            #expect(rectsEqual(covered, CGRect(origin: .zero, size: phone.screen)))
        }
    }

    /// Everything about the paper is a straight line in progress, so the same spring moves the
    /// window, scale and centre together, and the text (part of the one picture) can never jump.
    @Test(arguments: phones)
    func thePaperMovesInStraightLines(phone: Phone) {
        let layout = layout(phone)
        let a = layout.paper(progress: 0, rotationDegrees: 0)
        let b = layout.paper(progress: 1, rotationDegrees: 0)
        for p in stride(from: -0.05, through: 1.05, by: 0.05) {
            let m = layout.paper(progress: p, rotationDegrees: 0)
            #expect(abs(m.scale - (a.scale + (b.scale - a.scale) * p)) < 1e-9)
            #expect(abs(m.center.y - (a.center.y + (b.center.y - a.center.y) * p)) < 1e-9)
            #expect(abs(m.window.width - (a.window.width + (b.window.width - a.window.width) * p)) < 1e-9)
            #expect(abs(m.window.midX - layout.signSize.width / 2) < 1e-9, "always centred on the sign")
        }
        // Small steps in progress make small steps on screen: no frame jumps.
        var previous = layout.unturnedFrame(progress: 0)
        for step in 1...60 {
            let frame = layout.unturnedFrame(progress: CGFloat(step) / 60)
            #expect(abs(frame.minY - previous.minY) < 30 && abs(frame.width - previous.width) < 30)
            previous = frame
        }
    }

    @Test func marqueeWeightIsZeroOnTheCardAndOneOnTheSign() {
        #expect(StageLayout.marqueeWeight(progress: 0) == 0)
        #expect(StageLayout.marqueeWeight(progress: 0.15) == 0)
        #expect(StageLayout.marqueeWeight(progress: 0.85) == 1)
        #expect(StageLayout.marqueeWeight(progress: 1) == 1)
        #expect(StageLayout.marqueeWeight(progress: 1.04) == 1, "an overshoot stays at 1")
        #expect(StageLayout.marqueeWeight(progress: -0.04) == 0)
        var last: CGFloat = 0
        for step in 0...100 {
            let w = StageLayout.marqueeWeight(progress: CGFloat(step) / 100)
            #expect(w >= last)
            last = w
        }
    }

    // MARK: Sign coordinates

    /// The Dynamic Island (the portrait top) is the sign's leading edge on the left side and its
    /// trailing edge on the right side; the home indicator is the opposite edge.
    @Test func safeAreaMapsOntoTheSign() {
        let layout = layout(Self.phones[2])
        #expect(layout.signInsets(.landscapeLeft) == StageInsets(top: 0, left: 62, bottom: 0, right: 34))
        #expect(layout.signInsets(.landscapeRight) == StageInsets(top: 0, left: 34, bottom: 0, right: 62))
        let odd = StageLayout(screen: CGSize(width: 400, height: 800), safeArea: StageInsets(top: 1, left: 2, bottom: 3, right: 4), barTop: 400)
        #expect(odd.signInsets(.landscapeLeft) == StageInsets(top: 4, left: 1, bottom: 2, right: 3))
        #expect(odd.signInsets(.landscapeRight) == StageInsets(top: 2, left: 3, bottom: 4, right: 1))
    }

    @Test func signPointsLandWhereTheTurnPutsThem() {
        let layout = layout(Self.phones[2])
        let size = layout.signSize
        // The sign's top-left corner: on the left side (+90°) it is the screen's top-right.
        #expect(layout.screenPoint(fromSign: .zero, side: .landscapeLeft) == CGPoint(x: 402, y: 0))
        #expect(layout.screenPoint(fromSign: .zero, side: .landscapeRight) == CGPoint(x: 0, y: 874))
        // Its leading edge is the screen's top (the Dynamic Island) on the left side.
        #expect(layout.screenPoint(fromSign: CGPoint(x: 0, y: size.height / 2), side: .landscapeLeft) == CGPoint(x: 201, y: 0))
        #expect(layout.screenPoint(fromSign: CGPoint(x: 0, y: size.height / 2), side: .landscapeRight) == CGPoint(x: 201, y: 874))
        #expect(layout.screenPoint(fromSign: CGPoint(x: size.width / 2, y: size.height / 2), side: .landscapeLeft) == layout.screenCenter)
    }

    /// The controls sit along the sign's top edge, clear of the mapped safe area on both sides,
    /// and their screen rectangles stay on screen and out of the Dynamic Island strip.
    @Test(arguments: phones)
    func controlsStayClearOfTheSafeArea(phone: Phone) {
        let layout = layout(phone)
        for side in SignSide.allCases {
            let band = layout.controlBand(side)
            let insets = layout.signInsets(side)
            #expect(band.minX >= insets.left + StageLayout.controlMargin - 1e-9)
            #expect(band.maxX <= layout.signSize.width - insets.right - StageLayout.controlMargin + 1e-9)
            #expect(band.minY >= insets.top + StageLayout.controlMargin - 1e-9)
            #expect(band.height == 44)
            // Room for the two back buttons and both labelled export buttons.
            #expect(band.width > 88 + 10 + 2 * 200)
            let onScreen = layout.screenRect(fromSign: band, side: side)
            #expect(onScreen.minY >= phone.safeArea.top - 1e-9, "clear of the Dynamic Island or status bar")
            #expect(onScreen.maxY <= phone.screen.height - phone.safeArea.bottom + 1e-9, "clear of the home indicator")
            #expect(onScreen.minX >= 0 && onScreen.maxX <= phone.screen.width)
        }
    }

    @Test func degenerateSizesDoNotGoNegative() {
        let layout = StageLayout(screen: .zero, safeArea: StageInsets(), barTop: 0)
        #expect(layout.cardScale == 0)
        #expect(layout.cardFrame.width == 0)
        #expect(layout.controlBand(.landscapeLeft).width == 0)
    }

    // MARK: The hand-off from Options

    /// The paper in the Background row, from `OptionsLayout` with the same phone's safe area.
    private func rowFrame(_ phone: Phone, page: Int) -> CGRect {
        let safe = CGSize(width: phone.screen.width, height: phone.screen.height - phone.safeArea.top - phone.safeArea.bottom)
        return OptionsLayout(size: safe).paperFrame(page: page).offsetBy(dx: 0, dy: phone.safeArea.top)
    }

    /// The card runs from the row's paper to the Editing card on one straight line.
    @Test(arguments: phones)
    func handoffRunsFromTheRowToTheCard(phone: Phone) {
        let layout = layout(phone)
        for page in 0...BackgroundRow.photoPage {
            let row = rowFrame(phone, page: page)
            #expect(rectsEqual(layout.handoffCardFrame(0, from: row), row))
            #expect(rectsEqual(layout.handoffCardFrame(1, from: row), layout.cardFrame))
            let middle = layout.handoffCardFrame(0.5, from: row)
            #expect(abs(middle.midX - (row.midX + layout.cardFrame.midX) / 2) < 1e-9)
            #expect(abs(middle.width - (row.width + layout.cardFrame.width) / 2) < 1e-9)
        }
    }

    /// At the card's own frame the hand-off draws exactly the Editing card (no jump when the
    /// hand-off ends), and on the way the sign's picture fills the moving frame without
    /// showing more than the canvas.
    @Test(arguments: phones)
    func handoffPaperMatchesTheCard(phone: Phone) {
        let layout = layout(phone)
        #expect(layout.paper(progress: 0, rotationDegrees: 0, card: layout.cardFrame) == layout.paper(progress: 0, rotationDegrees: 0))
        #expect(layout.paper(progress: 0.4, rotationDegrees: 90, card: layout.cardFrame) == layout.paper(progress: 0.4, rotationDegrees: 90))
        let row = rowFrame(phone, page: 2)
        for step in 0...10 {
            let frame = layout.handoffCardFrame(CGFloat(step) / 10, from: row)
            let paper = layout.paper(progress: 0, rotationDegrees: 0, card: frame)
            #expect(abs(paper.window.width * paper.scale - frame.width) < 1e-6)
            #expect(abs(paper.window.height * paper.scale - frame.height) < 1e-6)
            #expect(paper.window.width <= layout.cardWindow.width + 1e-6)
            #expect(paper.window.height <= layout.cardWindow.height + 1e-6)
            #expect(abs(paper.center.x - frame.midX) < 1e-9 && abs(paper.center.y - frame.midY) < 1e-9)
        }
    }

    /// The row's picture and the card's picture: never both fully shown, never both gone, and
    /// at each end exactly one of them.
    @Test func handoffBlendNeverSwapsOrEmpties() {
        #expect(StageLayout.handoffCardOpacity(0) == 0)
        #expect(StageLayout.handoffStackOpacity(0) == 1)
        #expect(StageLayout.handoffCardOpacity(1) == 1)
        #expect(StageLayout.handoffStackOpacity(1) == 0)
        var previousCard: CGFloat = 0
        var previousStack: CGFloat = 1
        for step in 1..<100 {
            let h = CGFloat(step) / 100
            let card = StageLayout.handoffCardOpacity(h)
            let stack = StageLayout.handoffStackOpacity(h)
            #expect(!(card >= 1 && stack >= 1), "both fully shown at \(h)")
            // The card is opaque, so what covers the paper's place is the card plus what of the
            // stack shows through around it: never less than the more opaque of the two.
            #expect(max(card, stack) >= 0.5, "the paper fades out at \(h)")
            #expect(card >= previousCard && stack <= previousStack, "monotonic")
            previousCard = card
            previousStack = stack
        }
    }

    private func rectsEqual(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 1e-9 && abs(a.minY - b.minY) < 1e-9 && abs(a.width - b.width) < 1e-9 && abs(a.height - b.height) < 1e-9
    }
}
