import CoreGraphics

/// Insets of the portrait screen, or of the sign as the person holding it sees it.
struct StageInsets: Equatable, Sendable {
    var top: CGFloat = 0
    var left: CGFloat = 0
    var bottom: CGFloat = 0
    var right: CGFloat = 0
}

/// The stage's geometry (DESIGN.md, "The stage"), as pure numbers so it can be unit tested at
/// every iPhone width. Everything is in the portrait screen's points (the app's only interface
/// orientation) except where it says "sign coordinates": the sign as the person holding the
/// phone on its side sees it, `signSize` wide, origin at its top-left, y down.
///
/// **The paper is one object.** It is always the sign's own picture, rendered at `signSize`
/// (the screen with width and height swapped). In Editing the stage shows a window onto the
/// middle of it, the 3:2 reference canvas that holds the fitted text (`ShoutCanvas`), scaled
/// down to a card in the upper part of the screen. Starting the shout moves one progress value
/// from 0 to 1: the window widens to the whole sign, the scale grows to 1, the centre moves to
/// the screen's centre, and the paper turns a quarter turn. Every one of those is a straight
/// line in progress, so the spring that drives progress moves them together, and a reversal
/// mid-way is the same line backwards. Because the picture never changes, the text cannot jump
/// in size or position at either end.
struct StageLayout: Equatable, Sendable {
    /// The portrait screen, points.
    let screen: CGSize
    /// The portrait safe area (container insets: the Dynamic Island or status bar on top, the
    /// home indicator at the bottom; never the keyboard).
    let safeArea: StageInsets
    /// The top of the text bar while the keyboard is up (screen y). The card is centred in the
    /// space above it and stays put while the keyboard goes down and comes back.
    let barTop: CGFloat

    /// Space between the card and the screen's sides.
    static let cardMargin: CGFloat = 16
    /// Space between the card and the safe area's top, and between the card and the text bar.
    static let cardGap: CGFloat = 12
    /// Space between the shout's controls and the sign's (safe) edges.
    static let controlMargin: CGFloat = 16
    /// The controls' height: glass buttons with 44 pt targets.
    static let controlHeight: CGFloat = 44

    var screenCenter: CGPoint { CGPoint(x: screen.width / 2, y: screen.height / 2) }

    /// The sign's size in sign coordinates: the screen turned on its side.
    var signSize: CGSize { CGSize(width: screen.height, height: screen.width) }

    /// The shout's reference canvas on the sign (sign coordinates).
    var canvas: ShoutCanvas { ShoutCanvas(size: signSize) }

    /// What the card shows of the sign: the 3:2 canvas, centred (sign coordinates).
    var cardWindow: CGRect { canvas.canvasFrame }

    /// The space the card is centred in: below the safe area's top, above the text bar,
    /// inside the side margins.
    var cardRegion: CGRect {
        let top = safeArea.top + Self.cardGap
        let bottom = barTop - Self.cardGap
        return CGRect(
            x: Self.cardMargin,
            y: top,
            width: max(screen.width - 2 * Self.cardMargin, 0),
            height: max(bottom - top, 0)
        )
    }

    /// The card's scale: sign points to screen points, as large as the region allows.
    var cardScale: CGFloat {
        let window = cardWindow
        guard window.width > 0, window.height > 0 else { return 0 }
        return max(min(cardRegion.width / window.width, cardRegion.height / window.height), 0)
    }

    /// The card on screen in Editing.
    var cardFrame: CGRect {
        let width = cardWindow.width * cardScale
        let height = cardWindow.height * cardScale
        let region = cardRegion
        return CGRect(x: region.midX - width / 2, y: region.midY - height / 2, width: width, height: height)
    }

    /// Where the paper is at one moment of the move.
    struct Paper: Equatable, Sendable {
        /// The centre of the sign's picture on screen.
        var center: CGPoint
        /// Screen points per sign point.
        var scale: CGFloat
        /// The turn, degrees, clockwise positive.
        var rotationDegrees: Double
        /// The part of the sign that shows (sign coordinates), always centred on the sign.
        var window: CGRect
    }

    /// The paper at `progress` (0: the card in Editing, 1: the full-screen sign) turned by
    /// `rotationDegrees`. Progress outside 0...1 (a spring's overshoot) extends the same lines.
    func paper(progress: CGFloat, rotationDegrees: Double) -> Paper {
        paper(progress: progress, rotationDegrees: rotationDegrees, card: cardFrame)
    }

    /// The same move, starting from the card at `card` instead of `cardFrame` (the hand-off
    /// from Options passes the card's frame on its way from the row). The sign's picture
    /// aspect-fills `card` with the canvas window: the scale is the larger of the two ratios, so
    /// the window is never larger than the canvas, and at `cardFrame` it is exactly the canvas.
    func paper(progress: CGFloat, rotationDegrees: Double, card: CGRect) -> Paper {
        let canvasWindow = cardWindow
        let size = signSize
        let startScale: CGFloat = if canvasWindow.width > 0, canvasWindow.height > 0 {
            max(card.width / canvasWindow.width, card.height / canvasWindow.height)
        } else { 0 }
        let startWidth = startScale > 0 ? card.width / startScale : canvasWindow.width
        let startHeight = startScale > 0 ? card.height / startScale : canvasWindow.height
        let width = lerp(startWidth, size.width, progress)
        let height = lerp(startHeight, size.height, progress)
        return Paper(
            center: CGPoint(x: lerp(card.midX, screenCenter.x, progress), y: lerp(card.midY, screenCenter.y, progress)),
            scale: lerp(startScale, 1, progress),
            rotationDegrees: rotationDegrees,
            window: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
        )
    }

    // MARK: The hand-off from Options

    /// The card's frame during the Options-to-Editing hand-off: `handoff` 0 is the paper in the
    /// Background row (`rowFrame`, screen points), 1 is the Editing card. A straight line, so the
    /// spring driving `handoff` moves and resizes it in one piece, and a reversal retraces it.
    func handoffCardFrame(_ handoff: CGFloat, from rowFrame: CGRect) -> CGRect {
        let card = cardFrame
        return CGRect(
            x: lerp(rowFrame.minX, card.minX, handoff),
            y: lerp(rowFrame.minY, card.minY, handoff),
            width: lerp(rowFrame.width, card.width, handoff),
            height: lerp(rowFrame.height, card.height, handoff)
        )
    }

    /// The row's picture of the paper (the photographed stack or board, or the print) and the
    /// card's picture of it (the sign's own rendering) are two pictures of one object, so the
    /// hand-off blends them while they share one moving frame. The card comes in over the stack
    /// first (the card is opaque, so the table never shows through where both are), then the
    /// stack's edges go: at no moment are both fully shown with nothing between, or neither.
    static func handoffCardOpacity(_ handoff: CGFloat) -> CGFloat {
        smoothstep((handoff - 0.08) / 0.5)
    }

    static func handoffStackOpacity(_ handoff: CGFloat) -> CGFloat {
        1 - smoothstep((handoff - 0.42) / 0.46)
    }

    /// The paper's frame on screen when it is not turned (Editing): the card at progress 0.
    func unturnedFrame(progress: CGFloat) -> CGRect {
        let paper = paper(progress: progress, rotationDegrees: 0)
        let width = paper.window.width * paper.scale
        let height = paper.window.height * paper.scale
        return CGRect(x: paper.center.x - width / 2, y: paper.center.y - height / 2, width: width, height: height)
    }

    /// In scroll mode the card shows the fitted text (the preview always fitted, SPEC 2.2) and
    /// the sign shows the marquee: how far the marquee has taken over at `progress`. 0 up to
    /// progress 0.15, 1 from 0.85, smooth in between.
    static func marqueeWeight(progress: CGFloat) -> CGFloat {
        let t = min(max((progress - 0.15) / 0.7, 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: Sign coordinates

    /// The real safe area mapped onto the sign for `side` (sign coordinates). On the left side
    /// (+90°) the screen's top, with the Dynamic Island, is the sign's left edge and the home
    /// indicator is its right edge; the other side is the mirror image.
    func signInsets(_ side: SignSide) -> StageInsets {
        switch side {
        case .landscapeLeft:
            StageInsets(top: safeArea.right, left: safeArea.top, bottom: safeArea.left, right: safeArea.bottom)
        case .landscapeRight:
            StageInsets(top: safeArea.left, left: safeArea.bottom, bottom: safeArea.right, right: safeArea.top)
        }
    }

    /// The band along the sign's top edge that holds the controls, inside the mapped safe area
    /// (sign coordinates): double-back and back at its leading end, export at its trailing end.
    func controlBand(_ side: SignSide) -> CGRect {
        let insets = signInsets(side)
        let left = insets.left + Self.controlMargin
        let right = signSize.width - insets.right - Self.controlMargin
        return CGRect(x: left, y: insets.top + Self.controlMargin, width: max(right - left, 0), height: Self.controlHeight)
    }

    /// Where "Saved to Photos" sits: centred near the sign's bottom edge (sign coordinates).
    func savedNoteCenter(_ side: SignSide) -> CGPoint {
        let insets = signInsets(side)
        let left = insets.left, right = signSize.width - insets.right
        return CGPoint(x: (left + right) / 2, y: signSize.height - insets.bottom - 24 - 22)
    }

    /// Where a point of the full-screen sign on `side` appears on the portrait screen.
    func screenPoint(fromSign point: CGPoint, side: SignSide) -> CGPoint {
        let dx = point.x - signSize.width / 2
        let dy = point.y - signSize.height / 2
        switch side {
        case .landscapeLeft:
            // A quarter turn clockwise: sign right is screen down, sign down is screen left.
            return CGPoint(x: screenCenter.x - dy, y: screenCenter.y + dx)
        case .landscapeRight:
            return CGPoint(x: screenCenter.x + dy, y: screenCenter.y - dx)
        }
    }

    /// The screen rectangle covered by a rectangle of the full-screen sign on `side`.
    func screenRect(fromSign rect: CGRect, side: SignSide) -> CGRect {
        let a = screenPoint(fromSign: CGPoint(x: rect.minX, y: rect.minY), side: side)
        let b = screenPoint(fromSign: CGPoint(x: rect.maxX, y: rect.maxY), side: side)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + (b - a) * t
}

/// 0 below 0, 1 above 1, smooth in between.
private func smoothstep(_ x: CGFloat) -> CGFloat {
    let t = min(max(x, 0), 1)
    return t * t * (3 - 2 * t)
}
