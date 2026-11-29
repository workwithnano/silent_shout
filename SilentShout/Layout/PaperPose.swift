import CoreGraphics

/// What the hand-off lifts out of the Background row, and how.
struct PaperLift: Equatable, Sendable {
    enum Style: Equatable, Sendable {
        /// The paper in the row moves and resizes into the card (one frame shared by the row's
        /// picture and the card's, cross-blended on the way).
        case move
        /// The row rests on the blank print, which is not the paper the card shows (the previous
        /// paper stays selected until a photo is chosen): the print fades where it lies and the
        /// card fades in where it rests. Nothing pretends one becomes the other.
        case crossFade
    }

    var style: Style
    /// The paper in the row, screen points.
    var frame: CGRect
    /// The row's picture: an image, and the paper's rectangle inside it (image points).
    var paperInImage: CGRect
    var imageSize: CGSize
}

/// Where everything the paper view draws is at one moment, for one value each of the three
/// motions (DESIGN.md "The stage" and "Options to Editing"). Pure, so it can be tested and sampled
/// ahead for Core Animation (`PaperView`).
///
/// - `progress`: 0 the Editing card, 1 the full-screen sign.
/// - `rotationDegrees`: the paper's turn, clockwise positive.
/// - `handoff`: 0 the paper lying in the Background row, 1 the Editing card (and on into the shout).
struct PaperPose: Equatable, Sendable {
    /// The sign's picture: its centre on screen, scale (screen points per sign point), turn
    /// (radians) and the part of it that shows (sign coordinates, centred on the sign).
    var center: CGPoint
    var scale: CGFloat
    var rotation: CGFloat
    var window: CGRect
    var cardOpacity: CGFloat

    /// The row's picture of the paper (when lifting): the paper's frame (unturned size, centre,
    /// turn) and how much of the row's picture shows.
    var rowCenter: CGPoint = .zero
    var rowSize: CGSize = .zero
    var rowRotation: CGFloat = 0
    var rowOpacity: CGFloat = 0

    /// The contact shadow under the card, in the card's own (unscaled) coordinates, so it stays
    /// the same size on screen whatever the scale.
    var shadowRadius: CGFloat { PaperPose.shadowRadius / max(scale, 0.01) }
    var shadowOffset: CGFloat { PaperPose.shadowOffset / max(scale, 0.01) }

    static let shadowRadius: CGFloat = 10
    static let shadowOffset: CGFloat = 4
    static let shadowOpacity: Float = 0.45

    /// The shadow's strength: full under the card, gone once the sign covers the screen (where
    /// nothing of it could show, and a fade of the whole sign would let its dark through).
    var shadowStrength: Float {
        Float(1 - Self.smoothstep((progress - 0.9) / 0.1)) * Self.shadowOpacity
    }

    /// The progress this pose was made for.
    private(set) var progress: CGFloat = 0

    init(layout: StageLayout, progress: CGFloat, rotationDegrees: Double, handoff: CGFloat, lift: PaperLift?) {
        var card = layout.cardFrame
        var cardOpacity: CGFloat = 1
        var rowOpacity: CGFloat = 0
        var rowFrame: CGRect = .zero
        if let lift, handoff < 1 {
            switch lift.style {
            case .move:
                card = layout.handoffCardFrame(handoff, from: lift.frame)
                // The two pictures blend only once the sign has shrunk to about the card's size
                // (double-back runs the leave and the hand-off together): the stack's other
                // sheets never show beside a sign that is still large. The blend's own curves
                // keep the paper opaque at every point of it.
                let blend = handoff + (1 - handoff) * Self.smoothstep(progress / 0.15)
                cardOpacity = StageLayout.handoffCardOpacity(blend)
                rowOpacity = StageLayout.handoffStackOpacity(blend)
            case .crossFade:
                cardOpacity = Self.smoothstep(handoff)
                rowOpacity = 1 - Self.smoothstep(handoff)
                rowFrame = lift.frame
            }
        }
        let paper = layout.paper(progress: progress, rotationDegrees: rotationDegrees, card: card)
        var scale = paper.scale
        if progress >= 0.9995 {
            // A half turn: the sign stays over the whole screen all the way round.
            scale *= Self.coverFactor(rotationDegrees: rotationDegrees, sign: layout.signSize, screen: layout.screen)
        }
        self.progress = progress
        center = paper.center
        self.scale = scale
        rotation = CGFloat(paper.rotationDegrees * .pi / 180)
        window = paper.window
        self.cardOpacity = cardOpacity
        self.rowOpacity = rowOpacity
        if let lift, handoff < 1 {
            switch lift.style {
            case .move:
                rowCenter = paper.center
                rowSize = CGSize(width: paper.window.width * paper.scale, height: paper.window.height * paper.scale)
                rowRotation = rotation
            case .crossFade:
                rowCenter = CGPoint(x: rowFrame.midX, y: rowFrame.midY)
                rowSize = rowFrame.size
                rowRotation = 0
            }
        }
    }

    /// How much larger than the screen-sized sign the sign must be, turned by `rotationDegrees`,
    /// to cover the whole screen: 1 on either side (±90°), up to about 2.2 half way round.
    static func coverFactor(rotationDegrees: Double, sign: CGSize, screen: CGSize) -> CGFloat {
        guard sign.width > 0, sign.height > 0 else { return 1 }
        let angle = rotationDegrees * .pi / 180
        let c = abs(CGFloat(cos(angle))), s = abs(CGFloat(sin(angle)))
        // The screen's half extents, seen from the turned sign.
        let ex = screen.width / 2 * c + screen.height / 2 * s
        let ey = screen.width / 2 * s + screen.height / 2 * c
        // A hair of tolerance so the factor is exactly 1 at rest.
        return max(1, (2 * ex / sign.width) - 1e-6, (2 * ey / sign.height) - 1e-6)
    }

    /// Where the row's picture goes inside the row's frame of `size`: scaled so its paper fills
    /// the frame (the larger of the two ratios), the paper centred. Frame-local coordinates.
    static func rowImageFrame(lift: PaperLift, rowSize: CGSize) -> CGRect {
        let paper = lift.paperInImage
        guard paper.width > 0, paper.height > 0 else { return .zero }
        let factor = max(rowSize.width / paper.width, rowSize.height / paper.height)
        return CGRect(
            x: rowSize.width / 2 - paper.midX * factor,
            y: rowSize.height / 2 - paper.midY * factor,
            width: lift.imageSize.width * factor,
            height: lift.imageSize.height * factor
        )
    }

    /// Between two poses of the same moment under two geometries (`PaperView` blends a change of
    /// geometry in rather than jumping).
    static func blend(_ a: PaperPose, _ b: PaperPose, _ t: CGFloat) -> PaperPose {
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        func mix(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: mix(p.x, q.x), y: mix(p.y, q.y)) }
        var pose = b
        pose.center = mix(a.center, b.center)
        pose.scale = mix(a.scale, b.scale)
        pose.rotation = mix(a.rotation, b.rotation)
        pose.window = CGRect(x: mix(a.window.minX, b.window.minX), y: mix(a.window.minY, b.window.minY),
                             width: mix(a.window.width, b.window.width), height: mix(a.window.height, b.window.height))
        pose.cardOpacity = mix(a.cardOpacity, b.cardOpacity)
        pose.rowCenter = mix(a.rowCenter, b.rowCenter)
        pose.rowSize = CGSize(width: mix(a.rowSize.width, b.rowSize.width), height: mix(a.rowSize.height, b.rowSize.height))
        pose.rowRotation = mix(a.rowRotation, b.rowRotation)
        pose.rowOpacity = mix(a.rowOpacity, b.rowOpacity)
        pose.progress = mix(a.progress, b.progress)
        return pose
    }

    private static func smoothstep(_ x: CGFloat) -> CGFloat {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }
}
