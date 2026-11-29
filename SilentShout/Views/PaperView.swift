import SwiftUI
import UIKit

/// The card's picture: an image and the rectangle it covers in sign coordinates (the whole sign,
/// or, while the message is being typed, just the card's window at the card's resolution).
struct PaperPicture: Equatable {
    let image: UIImage
    let frame: CGRect

    static func == (lhs: PaperPicture, rhs: PaperPicture) -> Bool {
        lhs.image === rhs.image && lhs.frame == rhs.frame
    }
}

/// Scroll mode's line on the paper.
struct PaperMarquee: Equatable {
    var text: String
    var font: ShoutFont
    /// nil: held at its start position (the Editing card); else the media time it started.
    var start: CFTimeInterval?
}

/// Where the three motions are going.
struct PaperTargets: Equatable {
    /// 0: the Editing card; 1: the full-screen sign.
    var progress: Double
    /// The paper's turn, degrees, clockwise positive.
    var rotationDegrees: Double
    /// 0: lying in the Background row; 1: the Editing card.
    var handoff: Double
}

/// The paper on the stage, drawn and moved by Core Animation (DESIGN.md, "The stage" and
/// "Options to Editing"). SwiftUI only says where each motion is going (`PaperTargets`); this
/// view runs the spring itself (`SpringChannel`, the curve of `.spring(duration:bounce: 0)`),
/// samples `PaperPose` along it and hands the whole motion to the render server as keyframes.
/// So the paper moves from the first frame after a tap even while the main thread is busy (the
/// keyboard going down or coming up does tens of milliseconds of work there), and a change of
/// target mid-move carries on from where the paper is, at the speed it has.
///
/// Layers, bottom to top: the row's picture of the paper (the photographed stack or board, or
/// the print) while the hand-off lifts it; the card's contact shadow; the card, which clips the
/// sign's picture (and in scroll mode the marquee) to the part that shows.
final class PaperView: UIView {
    private let rowView = UIView()
    private let rowImageView = UIView()
    /// The card and its shadow fade as one (group opacity): fading them separately would let
    /// the shadow's dark show through the half-transparent card onto the row's picture.
    private let paperGroup = UIView()
    private let shadowView = UIView()
    /// Cuts the card's own rectangle out of its shadow, so the shadow never darkens anything
    /// seen through a card that is fading.
    private let shadowMask = CAShapeLayer()
    private let cardView = UIView()
    private let pictureView = UIView()
    private var marqueeView: MarqueeView?

    private var progress = SpringChannel.resting(0, duration: Motion.stageDuration)
    private var rotation = SpringChannel.resting(0, duration: Motion.stageDuration)
    private var handoff = SpringChannel.resting(1, duration: Motion.handoffDuration)
    /// A change of geometry (the card's place once the keyboard's height is known, another
    /// keyboard, the row's paper) blends from the old geometry to the new one, so the paper never
    /// jumps, mid-move or at rest.
    private var blend = SpringChannel.resting(1, duration: Motion.settleDuration)
    private var previousGeometry: (layout: StageLayout, lift: PaperLift?)?
    private var targets: PaperTargets?
    private var layout: StageLayout?
    private var lift: PaperLift?
    private(set) var picture: PaperPicture?

    /// The poses sampled per second for Core Animation (it interpolates linearly between them).
    static let samplesPerSecond: Double = 120

    override func layoutSubviews() {
        super.layoutSubviews()
        paperGroup.frame = bounds
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
        for view in [rowView, rowImageView, paperGroup, shadowView, cardView, pictureView] {
            view.isUserInteractionEnabled = false
            view.autoresizingMask = []
            view.backgroundColor = .clear
        }
        rowView.addSubview(rowImageView)
        rowImageView.layer.contentsGravity = .resize
        rowImageView.layer.minificationFilter = .trilinear
        rowView.isHidden = true
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowOpacity = PaperPose.shadowOpacity
        shadowMask.fillRule = .evenOdd
        shadowView.layer.mask = shadowMask
        cardView.clipsToBounds = true
        cardView.layer.allowsEdgeAntialiasing = true
        shadowView.layer.allowsEdgeAntialiasing = true
        pictureView.layer.contentsGravity = .resize
        pictureView.layer.minificationFilter = .trilinear
        cardView.addSubview(pictureView)
        addSubview(rowView)
        paperGroup.layer.allowsGroupOpacity = true
        paperGroup.addSubview(shadowView)
        paperGroup.addSubview(cardView)
        addSubview(paperGroup)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Everything the view needs, each SwiftUI update. `animated` false (a transaction without
    /// animation, or Reduce Motion's still papers) puts the paper straight where it is going.
    func update(
        layout: StageLayout,
        targets: PaperTargets,
        animated: Bool,
        lift: PaperLift?,
        liftImage: UIImage?,
        picture: PaperPicture?,
        marquee: PaperMarquee?,
        displayScale: CGFloat
    ) {
        let now = CACurrentMediaTime()
        var moved = false
        if self.targets == nil {
            progress = .resting(targets.progress, duration: Motion.stageDuration)
            rotation = .resting(targets.rotationDegrees, duration: Motion.stageDuration)
            handoff = .resting(targets.handoff, duration: Motion.handoffDuration)
            moved = true
        } else if let old = self.targets {
            if old.progress != targets.progress {
                progress = animated
                    ? progress.retargeted(to: targets.progress, at: now, duration: Motion.stageDuration)
                    : .resting(targets.progress, duration: Motion.stageDuration)
                moved = true
            }
            if old.rotationDegrees != targets.rotationDegrees {
                rotation = animated
                    ? rotation.retargeted(to: targets.rotationDegrees, at: now, duration: Motion.stageDuration)
                    : .resting(targets.rotationDegrees, duration: Motion.stageDuration)
                moved = true
            }
            if old.handoff != targets.handoff {
                handoff = animated
                    ? handoff.retargeted(to: targets.handoff, at: now, duration: Motion.handoffDuration)
                    : .resting(targets.handoff, duration: Motion.handoffDuration)
                moved = true
            }
        }
        self.targets = targets
        let geometryChanged = layout != self.layout || lift != self.lift
        if geometryChanged, let oldLayout = self.layout, !isHidden, animated || isMoving(at: now) {
            previousGeometry = (oldLayout, self.lift)
            blend = SpringChannel(start: now, from: 0, velocity: 0, target: 1, omega: 2 * .pi / Motion.settleDuration)
        }
        self.layout = layout
        self.lift = lift

        setPicture(picture, layout: layout)
        setMarquee(marquee, layout: layout, displayScale: displayScale)
        if let liftImage, rowImageView.layer.contents as AnyObject? !== liftImage.cgImage {
            rowImageView.layer.contents = liftImage.cgImage
            rowImageView.layer.contentsScale = liftImage.scale
        }
        if moved || geometryChanged { run(from: now, layout: layout) }
    }

    /// True while any motion is still under way.
    func isMoving(at time: CFTimeInterval = CACurrentMediaTime()) -> Bool {
        [progress, rotation, handoff, blend].contains { $0.isMoving(at: time) }
    }

    // MARK: Content

    private func setPicture(_ picture: PaperPicture?, layout: StageLayout) {
        guard picture != self.picture else { return }
        self.picture = picture
        withoutActions {
            pictureView.layer.contents = picture?.image.cgImage
            pictureView.layer.contentsScale = picture?.image.scale ?? 1
            pictureView.frame = picture?.frame ?? CGRect(origin: .zero, size: layout.signSize)
        }
    }

    private func setMarquee(_ marquee: PaperMarquee?, layout: StageLayout, displayScale: CGFloat) {
        guard let marquee else {
            marqueeView?.removeFromSuperview()
            marqueeView = nil
            return
        }
        let view: MarqueeView
        if let marqueeView {
            view = marqueeView
        } else {
            view = MarqueeView()
            view.clock = .held
            cardView.addSubview(view)
            marqueeView = view
        }
        let size = layout.signSize
        withoutActions { view.frame = CGRect(origin: .zero, size: size) }
        view.configure(text: marquee.text, font: marquee.font, size: size, displayScale: displayScale)
        view.clock = marquee.start.map { .from($0) } ?? .held
    }

    // MARK: Motion

    private func pose(at time: CFTimeInterval, layout: StageLayout) -> PaperPose {
        let current = pose(at: time, layout: layout, lift: lift)
        guard let previousGeometry, blend.isMoving(at: time) else { return current }
        let old = pose(at: time, layout: previousGeometry.layout, lift: previousGeometry.lift)
        return PaperPose.blend(old, current, CGFloat(blend.value(at: time)))
    }

    private func pose(at time: CFTimeInterval, layout: StageLayout, lift: PaperLift?) -> PaperPose {
        PaperPose(
            layout: layout,
            progress: CGFloat(progress.value(at: time)),
            rotationDegrees: rotation.value(at: time),
            handoff: CGFloat(handoff.value(at: time)),
            lift: lift
        )
    }

    /// Sets the layers where the motions end, and, while any is under way, hands Core Animation
    /// the whole way there from `now`.
    private func run(from now: CFTimeInterval, layout: StageLayout) {
        let end = [progress, rotation, handoff, blend]
            .filter { $0.isMoving(at: now) }
            .map { $0.start + $0.settleTime }
            .max()
        let final = pose(at: end ?? now, layout: layout)
        withoutActions {
            for layer in animatedLayers { layer.removeAllAnimations() }
            apply(final)
        }
        guard let end, end > now else { return }
        ShoutLog.paperStarted()
        let duration = end - now
        let count = max(Int((duration * Self.samplesPerSecond).rounded(.up)), 1)
        let poses = (0...count).map { pose(at: now + duration * Double($0) / Double(count), layout: layout) }
        let begin = layer.convertTime(now, from: nil)
        func add(_ layer: CALayer, _ keyPath: String, _ values: [Any]) {
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.values = values
            animation.calculationMode = .linear
            animation.duration = duration
            animation.beginTime = begin
            animation.fillMode = .backwards
            layer.add(animation, forKey: "paper.\(keyPath)")
        }
        add(cardView.layer, "position", poses.map { NSValue(cgPoint: $0.center) })
        add(cardView.layer, "bounds", poses.map { NSValue(cgRect: $0.window) })
        add(cardView.layer, "transform", poses.map { NSValue(caTransform3D: Self.transform($0.rotation, $0.scale)) })
        add(paperGroup.layer, "opacity", poses.map { NSNumber(value: Float($0.cardOpacity)) })
        add(shadowView.layer, "position", poses.map { NSValue(cgPoint: $0.center) })
        add(shadowView.layer, "bounds", poses.map { NSValue(cgRect: $0.window) })
        add(shadowView.layer, "transform", poses.map { NSValue(caTransform3D: Self.transform($0.rotation, $0.scale)) })
        add(shadowView.layer, "shadowPath", poses.map { CGPath(rect: $0.window, transform: nil) })
        add(shadowView.layer, "shadowOpacity", poses.map { NSNumber(value: $0.shadowStrength) })
        add(shadowMask, "path", poses.map { Self.shadowMaskPath($0) })
        add(shadowMask, "position", poses.map { NSValue(cgPoint: CGPoint(x: $0.window.midX, y: $0.window.midY)) })
        add(shadowMask, "bounds", poses.map { NSValue(cgRect: $0.window) })
        add(shadowView.layer, "shadowRadius", poses.map { NSNumber(value: Double($0.shadowRadius)) })
        add(shadowView.layer, "shadowOffset", poses.map { NSValue(cgSize: CGSize(width: 0, height: $0.shadowOffset)) })
        if let lift, poses.contains(where: { $0.rowOpacity > 0 }) {
            add(rowView.layer, "position", poses.map { NSValue(cgPoint: $0.rowCenter) })
            add(rowView.layer, "bounds", poses.map { NSValue(cgRect: CGRect(origin: .zero, size: $0.rowSize)) })
            add(rowView.layer, "transform", poses.map { NSValue(caTransform3D: CATransform3DMakeRotation($0.rowRotation, 0, 0, 1)) })
            add(rowView.layer, "opacity", poses.map { NSNumber(value: Float($0.rowOpacity)) })
            let frames = poses.map { PaperPose.rowImageFrame(lift: lift, rowSize: $0.rowSize) }
            add(rowImageView.layer, "position", frames.map { NSValue(cgPoint: CGPoint(x: $0.midX, y: $0.midY)) })
            add(rowImageView.layer, "bounds", frames.map { NSValue(cgRect: CGRect(origin: .zero, size: $0.size)) })
            rowView.isHidden = false
        }
    }

    private var animatedLayers: [CALayer] { [paperGroup.layer, cardView.layer, shadowView.layer, shadowMask, rowView.layer, rowImageView.layer] }

    private func apply(_ pose: PaperPose) {
        let transform = Self.transform(pose.rotation, pose.scale)
        cardView.layer.position = pose.center
        cardView.layer.bounds = pose.window
        cardView.layer.transform = transform
        paperGroup.layer.opacity = Float(pose.cardOpacity)
        shadowView.layer.position = pose.center
        shadowView.layer.bounds = pose.window
        shadowView.layer.transform = transform
        shadowView.layer.shadowPath = CGPath(rect: pose.window, transform: nil)
        shadowView.layer.shadowOpacity = pose.shadowStrength
        shadowMask.bounds = pose.window
        shadowMask.position = CGPoint(x: pose.window.midX, y: pose.window.midY)
        shadowMask.path = Self.shadowMaskPath(pose)
        shadowView.layer.shadowRadius = pose.shadowRadius
        shadowView.layer.shadowOffset = CGSize(width: 0, height: pose.shadowOffset)
        rowView.isHidden = lift == nil || pose.rowOpacity <= 0
        rowView.layer.position = pose.rowCenter
        rowView.layer.bounds = CGRect(origin: .zero, size: pose.rowSize)
        rowView.layer.transform = CATransform3DMakeRotation(pose.rowRotation, 0, 0, 1)
        rowView.layer.opacity = Float(pose.rowOpacity)
        if let lift {
            let frame = PaperPose.rowImageFrame(lift: lift, rowSize: pose.rowSize)
            rowImageView.layer.position = CGPoint(x: frame.midX, y: frame.midY)
            rowImageView.layer.bounds = CGRect(origin: .zero, size: frame.size)
        }
    }

    /// Everywhere around the card (far enough for the blur), but not the card itself.
    static func shadowMaskPath(_ pose: PaperPose) -> CGPath {
        let path = CGMutablePath()
        let margin = (PaperPose.shadowRadius * 3 + PaperPose.shadowOffset) / max(pose.scale, 0.01)
        path.addRect(pose.window.insetBy(dx: -margin, dy: -margin))
        path.addRect(pose.window)
        return path
    }

    static func transform(_ rotation: CGFloat, _ scale: CGFloat) -> CATransform3D {
        CATransform3DScale(CATransform3DMakeRotation(rotation, 0, 0, 1), scale, scale, 1)
    }

    private func withoutActions(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }
}

/// `PaperView` in SwiftUI. The view is told only where each motion is going; whether the change
/// animates comes from the transaction (a change made without animation lands at once).
struct PaperRepresentable: UIViewRepresentable {
    let layout: StageLayout
    let targets: PaperTargets
    var animates = true
    let lift: PaperLift?
    let liftImage: UIImage?
    let picture: PaperPicture?
    let marquee: PaperMarquee?
    let displayScale: CGFloat
    var isHidden = false

    func makeUIView(context: Context) -> PaperView {
        PaperView()
    }

    func updateUIView(_ view: PaperView, context: Context) {
        let animated = animates && context.transaction.animation != nil && !context.transaction.disablesAnimations
        view.update(
            layout: layout,
            targets: targets,
            animated: animated,
            lift: lift,
            liftImage: liftImage,
            picture: picture,
            marquee: marquee,
            displayScale: displayScale
        )
        // Shown and hidden in the same frame as the row's photograph goes and comes back.
        if view.isHidden != isHidden { view.isHidden = isHidden }
    }
}
