import CoreGraphics
import Foundation
import Testing
@testable import SilentShout

@Suite("Carousel paging")
struct CarouselPagingTests {
    @Test(arguments: [
        // (offset, expected page) for 3 pages of 320
        (CGFloat(0), 0),
        (159, 0),
        (160, 1), // switches at 50% of the way
        (320, 1),
        (479, 1),
        (480, 2),
        (640, 2),
    ])
    func switchesHalfwayAcross(offset: CGFloat, expected: Int) {
        #expect(CarouselPaging.page(forOffset: offset, pageWidth: 320, count: 3) == expected)
    }

    @Test func clampsWhileOverscrolling() {
        // The original could store -1 (bouncing past the first page) or `count` (past the last).
        #expect(CarouselPaging.page(forOffset: -200, pageWidth: 320, count: 3) == 0)
        #expect(CarouselPaging.page(forOffset: 800, pageWidth: 320, count: 3) == 2)
        #expect(CarouselPaging.page(forOffset: 10_000, pageWidth: 402, count: 2) == 1)
    }

    @Test func worksAtAnyPageWidth() {
        #expect(CarouselPaging.page(forOffset: 200, pageWidth: 402, count: 3) == 0)
        #expect(CarouselPaging.page(forOffset: 201, pageWidth: 402, count: 3) == 1)
        #expect(CarouselPaging.page(forOffset: 660, pageWidth: 440, count: 3) == 2)
    }

    @Test func degenerateInputs() {
        #expect(CarouselPaging.page(forOffset: 100, pageWidth: 0, count: 3) == 0)
        #expect(CarouselPaging.page(forOffset: .nan, pageWidth: 320, count: 3) == 0)
        #expect(CarouselPaging.page(forOffset: 100, pageWidth: 320, count: 0) == 0)
    }
}

@Suite("Scroll transition")
struct ScrollTransitionTests {
    @Test func restingPageIsUntouched() {
        #expect(CarouselPaging.scaleWhileScrolling(distance: 0) == 1)
        #expect(CarouselPaging.opacityWhileScrolling(distance: 0) == 1)
    }

    @Test func subtleAndBounded() {
        #expect(CarouselPaging.scaleWhileScrolling(distance: 1) >= 0.9)
        #expect(CarouselPaging.scaleWhileScrolling(distance: -3) == CarouselPaging.scaleWhileScrolling(distance: 1))
        #expect(CarouselPaging.opacityWhileScrolling(distance: 0.5) > CarouselPaging.opacityWhileScrolling(distance: 1))
        #expect(CarouselPaging.opacityWhileScrolling(distance: 1) >= 0.5)
    }
}

@Suite("Options layout")
struct OptionsLayoutTests {
    /// Safe-area sizes in portrait: an SE-class 375 pt phone (667 tall, 20 pt status bar, no
    /// home indicator), iPhone 17 Pro 402x874 (62/34 insets) and a Pro Max-class 440x956 (62/34).
    static let sizes: [CGSize] = [
        CGSize(width: 375, height: 647),
        CGSize(width: 402, height: 778),
        CGSize(width: 440, height: 860),
    ]

    /// A callout body of a typical size ("Presentation" in subheadline semibold, padded).
    static let calloutBody = CGSize(width: 118, height: 30)
    /// The system page indicator's width for four pages.
    static let dotsWidth: CGFloat = 112

    @Test(arguments: sizes)
    func everythingFitsInsideTheSafeArea(size: CGSize) {
        let layout = OptionsLayout(size: size)
        let bounds = CGRect(origin: .zero, size: size)
        var frames = [layout.helpButtonFrame, layout.nextButtonFrame, layout.printFrame]
        for block in OptionBlock.allCases {
            frames += [
                layout.artFrame(block),
                layout.carouselFrame(block),
                layout.dotsFrame(block, width: Self.dotsWidth),
                layout.calloutBodyFrame(block, bodySize: Self.calloutBody),
            ]
        }
        for frame in frames {
            #expect(bounds.contains(frame), "\(frame) leaves \(bounds)")
        }
    }

    @Test(arguments: sizes)
    func nothingOverlaps(size: CGSize) {
        let layout = OptionsLayout(size: size)
        let blocks = OptionBlock.allCases
        for (upper, lower) in zip(blocks, blocks.dropFirst()) {
            #expect(layout.dotsFrame(upper, width: Self.dotsWidth).maxY <= layout.artFrame(lower).minY)
            #expect(layout.slotFrame(upper).maxY <= layout.slotFrame(lower).minY + 0.001)
        }
        #expect(layout.dotsFrame(.sizing, width: Self.dotsWidth).maxY <= layout.helpButtonFrame.minY)
        #expect(!layout.helpButtonFrame.intersects(layout.nextButtonFrame))
        // Each callout sits within its own row's slot, clear of the row above's page indicator.
        for block in blocks {
            let body = layout.calloutBodyFrame(block, bodySize: Self.calloutBody)
            #expect(body.minY >= layout.slotFrame(block).minY - 0.001, "\(block) callout leaves its slot")
            if let above = OptionBlock(rawValue: block.rawValue - 1) {
                #expect(!body.intersects(layout.dotsFrame(above, width: Self.dotsWidth)))
            }
        }
    }

    @Test(arguments: sizes)
    func rowsShareTheHeightEvenly(size: CGSize) {
        let layout = OptionsLayout(size: size)
        let tops = OptionBlock.allCases.map { layout.artFrame($0).minY }
        #expect(abs((tops[1] - tops[0]) - (tops[2] - tops[1])) < 0.001)
        #expect(abs((tops[1] - tops[0]) - layout.slotHeight) < 0.001)
        for block in OptionBlock.allCases {
            // Centred in its slot, horizontally and (art plus dots) vertically.
            let art = layout.artFrame(block)
            #expect(abs(art.midX - size.width / 2) < 0.001)
            let slot = layout.slotFrame(block)
            let contentBottom = layout.dotsCenter(block).y + OptionsLayout.dotsBand / 2
            #expect(abs((art.minY - slot.minY) - (slot.maxY - contentBottom)) < 0.001)
        }
    }

    /// The art scales with the width (objects read as objects), the same scale in every row.
    @Test(arguments: sizes)
    func artScalesWithTheWidth(size: CGSize) {
        let layout = OptionsLayout(size: size)
        #expect(layout.artScale >= 1.45)
        #expect(layout.artSize.width <= size.width * OptionsLayout.artWidthFraction + 0.001)
        #expect(abs(layout.artSize.width - 2 * layout.artSize.height) < 0.001)
    }

    @Test func largerPhonesGetLargerArt() {
        let scales = Self.sizes.map { OptionsLayout(size: $0).artScale }
        #expect(scales == scales.sorted())
    }

    /// The photo print is centred on the Background row's fourth page, as the papers are.
    @Test(arguments: sizes)
    func printIsCentredOnItsPage(size: CGSize) {
        let layout = OptionsLayout(size: size)
        let art = layout.artFrame(.texture)
        #expect(abs(layout.printFrame.midX - size.width / 2) < 0.01)
        #expect(abs(layout.printFrame.midY - art.midY) < 0.01)
        // The picture inside the border is 3:2, as the card's canvas is, so the photo is framed
        // the same on the print and on the card.
        let picture = layout.printPictureFrame
        #expect(abs(picture.width / picture.height - 1.5) < 0.01)
        #expect(layout.printFrame.contains(picture))
        #expect(abs(picture.midX - layout.printFrame.midX) < 0.01 && abs(picture.midY - layout.printFrame.midY) < 0.01)
        #expect(art.contains(layout.printFrame))
        #expect(layout.paperFrame(page: BackgroundRow.photoPage) == picture)
        for page in 0..<BackgroundRow.photoPage {
            #expect(art.contains(layout.paperFrame(page: page)))
        }
    }

    @Test(arguments: sizes)
    func calloutsPointAtTheirObjects(size: CGSize) {
        let layout = OptionsLayout(size: size)
        for block in OptionBlock.allCases {
            let tip = layout.calloutTip(block)
            #expect(layout.artFrame(block).contains(tip))
            let body = layout.calloutBodyFrame(block, bodySize: Self.calloutBody)
            // Above the tip by the pointer, and the tip under the body's span.
            #expect(abs(body.maxY + OptionsLayout.calloutPointerHeight - tip.y) < 0.001)
            #expect(body.minX <= tip.x && tip.x <= body.maxX)
        }
    }

    @Test(arguments: sizes)
    func buttonsAreAtLeast44Points(size: CGSize) {
        let layout = OptionsLayout(size: size)
        #expect(layout.helpButtonFrame.width >= 44 && layout.helpButtonFrame.height >= 44)
        #expect(layout.nextButtonFrame.maxX == size.width - OptionsLayout.buttonSideInset)
        #expect(layout.nextButtonFrame.maxY == size.height - OptionsLayout.buttonBottomInset)
        #expect(layout.helpButtonFrame.minX == OptionsLayout.buttonSideInset)
    }
}

@Suite("Sizing demos")
struct SizingDemoTests {
    /// A stand-in for the font: every capital is 0.6 wide at size 1.
    static func width(_ line: String) -> CGFloat { CGFloat(line.count) * 0.6 }

    @Test func loopsEveryFiveSeconds() {
        #expect(SizingDemo.loopTime(0) == 0)
        #expect(abs(SizingDemo.loopTime(5.5) - 0.5) < 1e-9)
        #expect(SizingDemo.loopTime(-2) == 0)
        #expect(SizingDemo.loopTime(.nan) == 0)
        #expect(SizingDemo.scaleLettersByFrame.count == 40)
    }

    @Test func typesOneWordPerLine() {
        #expect(SizingDemo.scaleLines(letters: 0) == [])
        #expect(SizingDemo.scaleLines(letters: 3) == ["SCA"])
        #expect(SizingDemo.scaleLines(letters: 5) == ["SCALE"])
        #expect(SizingDemo.scaleLines(letters: 6) == ["SCALE", "Y"])
        #expect(SizingDemo.scaleLines(letters: 13) == ["SCALE", "YOUR", "NOTE"])
        #expect(SizingDemo.scaleLines(letters: 99) == ["SCALE", "YOUR", "NOTE"])
    }

    /// The original's timing: the first letter at frame 1, the words finished by 2.5 s and
    /// held for the rest of the loop.
    @Test func typingFollowsTheOriginalFrames() {
        #expect(SizingDemo.scaleFrame(at: 0.05) == 0)
        #expect(SizingDemo.scaleLettersByFrame[SizingDemo.scaleFrame(at: 0.13)] == 1)
        #expect(SizingDemo.scaleLettersByFrame[SizingDemo.scaleFrame(at: 2.51)] == 13)
        #expect(SizingDemo.scaleLettersByFrame[SizingDemo.scaleFrame(at: 4.99)] == 13)
        #expect(SizingDemo.scaleLettersByFrame == SizingDemo.scaleLettersByFrame.sorted(), "letters only arrive")
    }

    @Test func wordsAlwaysFitTheBrackets() {
        let box = SizingDemo.scaleTextBox
        for letters in 1...13 {
            let lines = SizingDemo.scaleLines(letters: letters)
            let size = SizingDemo.scaleFontSize(lines: lines, width: Self.width)
            #expect(size <= SizingDemo.scaleMaxFontSize)
            let widest = lines.map(Self.width).max() ?? 0
            #expect(widest * size <= box.width + 0.001)
            let height = size * (SizingDemo.capHeightRatio + CGFloat(lines.count - 1) * SizingDemo.linePitchRatio)
            #expect(height <= box.height + 0.001)
        }
        // More words, smaller type.
        let one = SizingDemo.scaleFontSize(lines: ["SCALE"], width: Self.width)
        let three = SizingDemo.scaleFontSize(lines: ["SCALE", "YOUR", "NOTE"], width: Self.width)
        #expect(three < one)
    }

    /// A re-fit eases from the previous size rather than jumping.
    @Test func refitEases() {
        let frame = 15 // "SCALE / YOUR" becomes "SCALE / YOUR / N": a third line, smaller type
        let start = Double(frame) * SizingDemo.originalFrameInterval
        let before = SizingDemo.scaleFontSize(lines: ["SCALE", "YOUR"], width: Self.width)
        let after = SizingDemo.scaleFontSize(lines: ["SCALE", "YOUR", "N"], width: Self.width)
        #expect(abs(SizingDemo.scaleState(at: start + 0.0001, width: Self.width).fontSize - before) < 0.05)
        let middle = SizingDemo.scaleState(at: start + SizingDemo.refitDuration / 2, width: Self.width).fontSize
        #expect(middle < before && middle > after)
        #expect(abs(SizingDemo.scaleState(at: start + 0.12, width: Self.width).fontSize - after) < 0.001)
    }

    /// A page coming to life picks up where its still was: the hold shows the still's words.
    @Test func scaleHoldLooksLikeTheStill() {
        let hold = SizingDemo.scaleState(at: SizingDemo.scaleHoldStart, width: Self.width)
        let still = SizingDemo.scaleState(at: SizingDemo.scaleStillTime, width: Self.width)
        #expect(hold.lines == still.lines)
        #expect(abs(hold.fontSize - still.fontSize) < 0.001)
    }

    @Test func scrollMovesOnePeriodPerLoop() {
        let textWidth: CGFloat = 180
        let period = SizingDemo.scrollPeriod(textWidth: textWidth)
        let start = SizingDemo.scrollX(at: 0, textWidth: textWidth)
        #expect(abs(start - (SizingDemo.box.minX + SizingDemo.box.width * SizingDemo.scrollStartRatio)) < 0.001)
        #expect(abs(SizingDemo.scrollX(at: 2.5, textWidth: textWidth) - (start - period / 2)) < 0.001)
        // Seamless: the end of the loop is the start, one period on.
        #expect(abs(SizingDemo.scrollX(at: 4.99999, textWidth: textWidth) + period - start) < 0.01)
        #expect(SizingDemo.scrollX(at: 1, textWidth: textWidth) < start, "it moves left")
    }

    @Test func scrollStillStartsAtTheBrackets() {
        let textWidth: CGFloat = 180
        let time = SizingDemo.scrollStillTime(textWidth: textWidth)
        #expect(abs(SizingDemo.scrollX(at: time, textWidth: textWidth) - SizingDemo.box.minX) < 0.001)
    }
}

@Suite("Background row")
struct BackgroundRowTests {
    @Test func startsOnTheSelectedPaperOrThePhoto() {
        #expect(BackgroundRow(texture: .whiteboard, usesPhoto: false, hasPhoto: true).page == 1)
        let photo = BackgroundRow(texture: .whiteboard, usesPhoto: true, hasPhoto: true)
        #expect(photo.page == BackgroundRow.photoPage)
        #expect(photo.usesPhoto)
        // The flag without a stored photo (the file went missing) is not the photo.
        let missing = BackgroundRow(texture: .cardboard, usesPhoto: true, hasPhoto: false)
        #expect(missing.page == 2)
        #expect(!missing.usesPhoto)
    }

    @Test func restingOnThePhotoPageWithAPhotoSelectsIt() {
        var row = BackgroundRow(texture: .notecard, usesPhoto: false, hasPhoto: true)
        row.show(page: 3)
        #expect(row.usesPhoto)
        #expect(row.texture == .notecard, "the paper to fall back to is kept")
    }

    @Test func restingOnThePhotoPageWithoutOneKeepsThePaper() {
        var row = BackgroundRow(texture: .cardboard, usesPhoto: false, hasPhoto: false)
        row.show(page: 3)
        #expect(row.isOnPhotoPage)
        #expect(!row.usesPhoto)
        #expect(row.texture == .cardboard)
        // Choosing a photo there makes it the background.
        row.photoChosen()
        #expect(row.usesPhoto)
        #expect(row.hasPhoto)
        #expect(row.isOnPhotoPage)
    }

    @Test func swipingToAPaperSelectsItAndKeepsThePhoto() {
        var row = BackgroundRow(texture: .notecard, usesPhoto: true, hasPhoto: true)
        row.show(page: 1)
        #expect(!row.usesPhoto)
        #expect(row.hasPhoto)
        #expect(row.texture == .whiteboard)
        row.show(page: 3)
        #expect(row.usesPhoto, "and back again")
    }

    @Test func removingThePhotoFallsBackToTheLastPaper() {
        var row = BackgroundRow(texture: .whiteboard, usesPhoto: true, hasPhoto: true)
        row.photoRemoved()
        #expect(!row.usesPhoto)
        #expect(!row.hasPhoto)
        #expect(row.page == 1)
        #expect(row.texture == .whiteboard)
    }

    @Test func pagesAreClamped() {
        var row = BackgroundRow(texture: .notecard, usesPhoto: false, hasPhoto: false)
        row.show(page: -1)
        #expect(row.page == 0)
        row.show(page: 9)
        #expect(row.page == BackgroundRow.photoPage)
    }

    /// A relaunch with the photo active rests on page four; with a paper, on that paper.
    @Test func relaunch() {
        var row = BackgroundRow(texture: .notecard, usesPhoto: false, hasPhoto: false)
        row.show(page: 2)
        row.show(page: 3)
        row.photoChosen()
        let relaunched = BackgroundRow(texture: row.texture, usesPhoto: row.usesPhoto, hasPhoto: row.hasPhoto)
        #expect(relaunched.page == BackgroundRow.photoPage)
        #expect(relaunched.texture == .cardboard)
        // A page the user left the row on is kept while the row is rebuilt from settings.
        let onPhotoPage = BackgroundRow(page: 3, texture: .whiteboard, usesPhoto: false, hasPhoto: false)
        #expect(onPhotoPage.page == 3)
        let inconsistent = BackgroundRow(page: 0, texture: .whiteboard, usesPhoto: false, hasPhoto: false)
        #expect(inconsistent.page == 1, "a paper page is always the selected paper")
    }
}

@Suite("Settings reset for UI tests")
@MainActor
struct SettingsResetTests {
    @Test func resetRemovesEveryStoredKey() throws {
        let defaults = try #require(UserDefaults(suiteName: "SettingsResetTests"))
        defaults.removePersistentDomain(forName: "SettingsResetTests")
        let settings = ShoutSettings(defaults: defaults)
        settings.text = "hello"
        settings.font = .keyboard
        settings.texture = .cardboard
        settings.sizing = .scroll
        ShoutSettings.resetStoredOptions(in: defaults)
        let fresh = ShoutSettings(defaults: defaults)
        #expect(fresh.text == nil)
        #expect(fresh.font == .pencil)
        #expect(fresh.texture == .notecard)
        #expect(fresh.sizing == .scaleToFit)
    }
}
