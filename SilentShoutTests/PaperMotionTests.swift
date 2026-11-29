import CoreGraphics
import Testing
@testable import SilentShout

/// The paper's motion as `PaperView` hands it to Core Animation: the spring it samples, and the
/// poses along it.
@Suite("Paper motion")
struct PaperMotionTests {
    static let layout = StageLayout(screen: CGSize(width: 402, height: 874), safeArea: StageInsets(top: 62, left: 0, bottom: 34, right: 0), barTop: 494)

    // MARK: The spring

    /// The curve SwiftUI's `.spring(duration: d, bounce: 0)` draws: critically damped with
    /// ω = 2π / d, from rest: x(t) = 1 - (1 + ωt) e^(-ωt).
    @Test func fromRestItIsTheCriticallyDampedCurve() {
        let spring = SpringChannel(start: 10, from: 0, velocity: 0, target: 1, omega: 2 * .pi / 0.5)
        for t in stride(from: 0.0, through: 0.7, by: 0.05) {
            let w = 2 * Double.pi / 0.5 * t
            #expect(abs(spring.value(at: 10 + t) - (1 - (1 + w) * exp(-w))) < 1e-9)
        }
        #expect(spring.value(at: 9) == 0)
        #expect(spring.value(at: 10 + spring.settleTime) == 1, "it lands exactly")
        #expect(!spring.isMoving(at: 10 + spring.settleTime))
        // Landing is a step far below a pixel: under 0.05% of the distance just before it.
        #expect(abs(spring.value(at: 10 + spring.settleTime - 0.001) - 1) < 0.0005)
    }

    /// Retargeted mid-move, the value carries on from where it is at the speed it has: no jump
    /// in position or velocity.
    @Test func aReversalIsContinuous() {
        let duration = 0.5
        let out = SpringChannel(start: 0, from: 0, velocity: 0, target: 1, omega: 2 * .pi / duration)
        let back = out.retargeted(to: 0, at: 0.15, duration: duration)
        #expect(abs(back.value(at: 0.15) - out.value(at: 0.15)) < 1e-12)
        #expect(abs(back.velocityValue(at: 0.15) - out.velocityValue(at: 0.15)) < 1e-9)
        #expect(back.value(at: 0.15 + back.settleTime) == 0)
        // From that state it settles to within a hair of the target in its settle time.
        #expect(abs(back.value(at: 0.15 + back.settleTime - 0.001)) < 0.002)
    }

    // MARK: Poses

    @Test func atRestThePosesAreTheCardAndTheSign() {
        let card = PaperPose(layout: Self.layout, progress: 0, rotationDegrees: 0, handoff: 1, lift: nil)
        let frame = Self.layout.cardFrame
        #expect(abs(card.center.x - frame.midX) < 0.001 && abs(card.center.y - frame.midY) < 0.001)
        #expect(abs(card.window.width * card.scale - frame.width) < 0.001)
        #expect(card.cardOpacity == 1 && card.rowOpacity == 0)
        for side in SignSide.allCases {
            let sign = PaperPose(layout: Self.layout, progress: 1, rotationDegrees: side.rotationDegrees, handoff: 1, lift: nil)
            #expect(sign.scale == 1, "no cover scale at rest on either side")
            #expect(sign.window.size == Self.layout.signSize)
        }
    }

    /// Half way through a half turn the sign still covers the whole screen.
    @Test func aHalfTurnKeepsTheScreenCovered() {
        let screen = Self.layout.screen
        for degrees in stride(from: -90.0, through: 90.0, by: 5) {
            let pose = PaperPose(layout: Self.layout, progress: 1, rotationDegrees: degrees, handoff: 1, lift: nil)
            let angle = Double(pose.rotation)
            let c = abs(cos(angle)), s = abs(sin(angle))
            // The screen's corners, seen from the turned sign, lie inside it.
            let ex = screen.width / 2 * c + screen.height / 2 * s
            let ey = screen.width / 2 * s + screen.height / 2 * c
            #expect(ex <= pose.window.width / 2 * pose.scale + 0.01, "at \(degrees)°")
            #expect(ey <= pose.window.height / 2 * pose.scale + 0.01, "at \(degrees)°")
        }
        #expect(PaperPose.coverFactor(rotationDegrees: 0, sign: Self.layout.signSize, screen: screen) > 2)
    }

    static let lift = PaperLift(style: .move, frame: CGRect(x: 60, y: 300, width: 280, height: 190),
                                paperInImage: CGRect(x: 31.5, y: 2, width: 141, height: 96.5), imageSize: CGSize(width: 200, height: 100))

    /// Double-back runs the leave and the hand-off together: while the sign is still large, only
    /// the card shows (the stack's other sheets never appear beside it), and the paper is opaque
    /// all the way into the row.
    @Test func doubleBackShowsTheStackOnlyOnceTheSignIsSmall() {
        for step in 0...20 {
            let t = Double(step) / 20
            let progress = CGFloat(1 - (1 - (1 + 12.566 * t) * exp(-12.566 * t)))
            let handoff = CGFloat(1 - (1 - (1 + 11.424 * t) * exp(-11.424 * t)))
            let pose = PaperPose(layout: Self.layout, progress: progress, rotationDegrees: 90 * Double(progress), handoff: handoff, lift: Self.lift)
            if progress > 0.2 { #expect(pose.rowOpacity < 0.01, "at progress \(progress)") }
            // Opaque: where both show, together they cover.
            #expect(1 - (1 - pose.cardOpacity) * (1 - pose.rowOpacity) > 0.95, "at progress \(progress), handoff \(handoff)")
        }
    }

    /// From the blank print, nothing moves: the print fades where it lies, the card where it rests.
    @Test func theBlankPrintCrossFades() {
        var lift = Self.lift
        lift.style = .crossFade
        for h in stride(from: 0.0, through: 1.0, by: 0.1) {
            let pose = PaperPose(layout: Self.layout, progress: 0, rotationDegrees: 0, handoff: h, lift: lift)
            #expect(abs(pose.center.x - Self.layout.cardFrame.midX) < 0.001 && abs(pose.center.y - Self.layout.cardFrame.midY) < 0.001)
            if h < 1 { #expect(pose.rowCenter == CGPoint(x: lift.frame.midX, y: lift.frame.midY)) }
            #expect(abs(pose.cardOpacity + pose.rowOpacity - 1) < 0.001 || h >= 1)
        }
    }

    /// A change of geometry blends: half way, half way.
    @Test func geometryBlendsInsteadOfJumping() {
        let a = PaperPose(layout: Self.layout, progress: 0, rotationDegrees: 0, handoff: 1, lift: nil)
        let other = StageLayout(screen: Self.layout.screen, safeArea: Self.layout.safeArea, barTop: 700)
        let b = PaperPose(layout: other, progress: 0, rotationDegrees: 0, handoff: 1, lift: nil)
        let mid = PaperPose.blend(a, b, 0.5)
        #expect(abs(mid.center.y - (a.center.y + b.center.y) / 2) < 0.001)
        #expect(PaperPose.blend(a, b, 0) == a)
        #expect(abs(PaperPose.blend(a, b, 1).center.y - b.center.y) < 0.0001)
    }
}
