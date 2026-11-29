import CoreGraphics

/// Which option block on the Options screen, top to bottom as in `MainView.xib`.
enum OptionBlock: Int, CaseIterable, Sendable {
    /// "Writing tool", UserDefaults key `font`.
    case font = 0
    /// "Background", key `texture`.
    case texture = 1
    /// "Presentation", key `lettering`.
    case sizing = 2
}

/// Geometry of the Options screen (DESIGN.md, "Options screen"; SPEC.md sections 2.1 and 8),
/// computed from the safe-area size so it can be unit tested at every iPhone width.
///
/// The original art (200x100 points per option) scales with the screen width so the objects
/// read as objects: `artScale` makes it `artWidthFraction` of the width, unless the three rows
/// would not fit the height above the buttons, which they share evenly (one slot each, the
/// art and its page indicator centred in the slot). Pages are as wide as the screen, so at rest
/// a neighbour is never visible. The help callouts point at the place on each object the
/// original bubbles' tails touched, in art units, so they follow the art at any size.
struct OptionsLayout: Equatable, Sendable {
    /// The safe-area size the screen is laid out in.
    let size: CGSize

    /// The original art's size, in points; everything about an option is measured in it.
    static let artUnits = CGSize(width: 200, height: 100)
    /// The art's width as a share of the screen width.
    static let artWidthFraction: CGFloat = 0.84
    /// Room under the art for the page indicator (the system control is about 26 pt tall).
    static let dotsBand: CGFloat = 26
    /// The page indicator's centre below the art's bottom edge. The art has a few points of
    /// transparent margin at the bottom, so the dots sit close, as the original's did.
    static let dotsOffset: CGFloat = 10
    /// The least space above and below a row's art and dots inside its slot.
    static let rowPadding: CGFloat = 8
    /// Help and Next: round glass buttons (`GlassSymbolButton.size`).
    static let buttonSize: CGFloat = 44
    /// From the safe area's sides and bottom to the buttons. The same 16 pt margin as the
    /// Editing card and text bar, so the glass buttons line up from screen to screen.
    static let buttonSideInset: CGFloat = 16
    static let buttonBottomInset: CGFloat = 8
    /// Space between the rows' region and the buttons.
    static let buttonGap: CGFloat = 8

    /// The photo print on the Background row's fourth page, in art units: a 3:2 picture inside a
    /// thin border (`PrintArt`), about the width of the notecard stack's paper, centred in the art.
    static var printUnits: CGRect {
        let size = PrintArt.printUnits
        return CGRect(x: (artUnits.width - size.width) / 2, y: (artUnits.height - size.height) / 2, width: size.width, height: size.height)
    }

    /// The print's picture area, art units.
    static var printPictureUnits: CGRect {
        printUnits.insetBy(dx: PrintArt.borderUnits, dy: PrintArt.borderUnits)
    }

    /// Where each original bubble's tail touched its object, as a fraction of the 200x100 art
    /// (SPEC.md section 8: bubble frames against art at x 60, tail tip 87,32 inside the bubble).
    /// The Presentation callout points at the brackets' top-left corner instead: at the scaled
    /// size the original spot puts the body over the bracket.
    static func calloutTipFraction(_ block: OptionBlock) -> CGPoint {
        switch block {
        case .font: CGPoint(x: 0.18, y: 0.425)
        case .texture: CGPoint(x: 0.175, y: 0.32)
        case .sizing: CGPoint(x: 0.25, y: 0.2)
        }
    }

    /// The least distance from a callout to the safe area's sides.
    static let calloutSideInset: CGFloat = 12
    /// The callout's pointer: how far the tip is below the body, and its base width.
    static let calloutPointerHeight: CGFloat = 9
    static let calloutPointerWidth: CGFloat = 14
    /// The body's right edge is this far right of the tip (the pointer leans to the right end).
    static let calloutTipInset: CGFloat = 9

    // MARK: Rows

    var helpButtonFrame: CGRect {
        CGRect(
            x: Self.buttonSideInset,
            y: size.height - Self.buttonBottomInset - Self.buttonSize,
            width: Self.buttonSize,
            height: Self.buttonSize
        )
    }

    var nextButtonFrame: CGRect {
        CGRect(
            x: size.width - Self.buttonSideInset - Self.buttonSize,
            y: size.height - Self.buttonBottomInset - Self.buttonSize,
            width: Self.buttonSize,
            height: Self.buttonSize
        )
    }

    /// Height above the buttons that the three rows share.
    var rowRegionHeight: CGFloat {
        max(helpButtonFrame.minY - Self.buttonGap, 0)
    }

    var slotHeight: CGFloat { rowRegionHeight / 3 }

    /// Screen points per art point.
    var artScale: CGFloat {
        let byWidth = size.width * Self.artWidthFraction / Self.artUnits.width
        let byHeight = (slotHeight - Self.dotsBand - 2 * Self.rowPadding) / Self.artUnits.height
        return max(min(byWidth, byHeight), 0)
    }

    var artSize: CGSize {
        CGSize(width: Self.artUnits.width * artScale, height: Self.artUnits.height * artScale)
    }

    /// A row's slot: full width, one third of the region above the buttons.
    func slotFrame(_ block: OptionBlock) -> CGRect {
        CGRect(x: 0, y: slotHeight * CGFloat(block.rawValue), width: size.width, height: slotHeight)
    }

    /// Where the current option's art sits when the carousel rests on a page.
    func artFrame(_ block: OptionBlock) -> CGRect {
        let slot = slotFrame(block)
        let art = artSize
        let content = art.height + Self.dotsOffset + Self.dotsBand / 2
        return CGRect(
            x: (size.width - art.width) / 2,
            y: slot.minY + (slot.height - content) / 2,
            width: art.width,
            height: art.height
        )
    }

    /// The carousel: screen-wide pages, the art's height.
    func carouselFrame(_ block: OptionBlock) -> CGRect {
        let art = artFrame(block)
        return CGRect(x: 0, y: art.minY, width: size.width, height: art.height)
    }

    /// The page indicator's centre.
    func dotsCenter(_ block: OptionBlock) -> CGPoint {
        CGPoint(x: size.width / 2, y: artFrame(block).maxY + Self.dotsOffset)
    }

    /// The page indicator's frame (the system control's own height, `dotsBand`).
    func dotsFrame(_ block: OptionBlock, width: CGFloat) -> CGRect {
        let center = dotsCenter(block)
        return CGRect(x: center.x - width / 2, y: center.y - Self.dotsBand / 2, width: width, height: Self.dotsBand)
    }

    /// A rectangle given in art units, on screen, for the art of `block`.
    func artRect(_ units: CGRect, in block: OptionBlock) -> CGRect {
        let art = artFrame(block)
        let scale = artScale
        return CGRect(x: art.minX + units.minX * scale, y: art.minY + units.minY * scale,
                      width: units.width * scale, height: units.height * scale)
    }

    /// The photo print on the Background row's fourth page, at rest.
    var printFrame: CGRect { artRect(Self.printUnits, in: .texture) }

    /// The print's picture area, at rest.
    var printPictureFrame: CGRect { artRect(Self.printPictureUnits, in: .texture) }

    /// The paper the Options-to-Editing hand-off lifts: the photographed paper on a paper page,
    /// the print's picture on the photo page (its border fades as it becomes the card).
    func paperFrame(page: Int) -> CGRect {
        if page >= BackgroundRow.photoPage { return printPictureFrame }
        return artRect(ShoutTexture.clamped(page).carouselPaperRect, in: .texture)
    }

    // MARK: Help callouts

    /// The point each callout's pointer touches: near the leading top of its row's object.
    func calloutTip(_ block: OptionBlock) -> CGPoint {
        let art = artFrame(block)
        let fraction = Self.calloutTipFraction(block)
        return CGPoint(x: art.minX + art.width * fraction.x, y: art.minY + art.height * fraction.y)
    }

    /// The callout body's frame for a body of `bodySize`: above and to the left of the tip,
    /// ending `calloutTipInset` right of it, moved right if it would leave the safe area.
    func calloutBodyFrame(_ block: OptionBlock, bodySize: CGSize) -> CGRect {
        let tip = calloutTip(block)
        var x = tip.x + Self.calloutTipInset - bodySize.width
        x = max(x, Self.calloutSideInset)
        x = min(x, size.width - Self.calloutSideInset - bodySize.width)
        return CGRect(x: x, y: tip.y - Self.calloutPointerHeight - bodySize.height,
                      width: bodySize.width, height: bodySize.height)
    }
}

/// The carousel's page arithmetic (SPEC.md section 3).
enum CarouselPaging {
    /// The selected page for a horizontal offset: the original's
    /// `floor((offsetX - pageWidth / 2) / pageWidth) + 1`, so the choice switches when the
    /// carousel is 50% of the way to the next page, clamped to `0..<count` (PLAN ruling 10)
    /// because over-scrolling past either end would otherwise give -1 or `count`.
    static func page(forOffset offset: CGFloat, pageWidth: CGFloat, count: Int) -> Int {
        guard count > 0 else { return 0 }
        guard pageWidth > 0, offset.isFinite else { return 0 }
        let raw = Int(((offset - pageWidth / 2) / pageWidth).rounded(.down)) + 1
        return min(max(raw, 0), count - 1)
    }

    /// How far from rest a page is while the row scrolls: 0 at rest, 1 a whole page away.
    /// The scroll transition scales and fades by it.
    static func scaleWhileScrolling(distance: Double) -> CGFloat {
        1 - 0.08 * CGFloat(min(abs(distance), 1))
    }

    static func opacityWhileScrolling(distance: Double) -> Double {
        1 - 0.4 * min(abs(distance), 1)
    }
}
