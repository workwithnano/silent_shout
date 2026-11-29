import CoreGraphics
import QuartzCore
import SwiftUI

/// The app's motions in one place (DESIGN.md principle 3: springs, short, no bounce, every one
/// interruptible). Everything that moves on the stage or in Options takes its curve from here.
enum Motion {
    /// The card turning and growing into the sign and back, and a half turn.
    static let stageDuration: Double = 0.5
    /// Options to Editing and back: the paper between its row and the card.
    static let handoffDuration: Double = 0.55
    /// Small settling moves of the paper (its place changing with the keyboard's height).
    static let settleDuration: Double = 0.35
    /// Reduce Motion: cross-fades instead of travel, scale or turns.
    static let fadeDuration: Double = 0.25
    /// The shout's controls springing in and out, the export choices unfolding.
    static let controls = Animation.snappy(duration: 0.3)
    /// Small settling moves (a row scrolling to a page, the card re-centring for another keyboard).
    static let settle = Animation.smooth(duration: 0.35)
    /// The help callouts springing in (the one place with a little bounce: a label popping up),
    /// one after another.
    static let callout = Animation.spring(duration: 0.35, bounce: 0.12)
    static let calloutStagger: Double = 0.06
    /// Things that simply go: the callouts leaving together.
    static let quickFade = Animation.easeOut(duration: 0.18)
    /// The text bar going ahead of the keyboard on the way back to Options (the keyboard drops it
    /// under itself at once).
    static let barDismiss = Animation.easeOut(duration: 0.1)
    /// "Saved to Photos" arriving and, a moment later, going.
    static let noteIn = Animation.easeInOut(duration: 0.25)
    static let noteOut = Animation.easeInOut(duration: 0.4)

    static var stage: Animation { .spring(duration: stageDuration, bounce: 0) }
    static var handoff: Animation { .spring(duration: handoffDuration, bounce: 0) }
    static var fade: Animation { .easeInOut(duration: fadeDuration) }
}

/// One value moving on a critically damped spring, the curve SwiftUI's
/// `.spring(duration: d, bounce: 0)` draws (stiffness (2π/d)², damping 4π/d, mass 1), as a pure
/// function of time so Core Animation can be handed the whole motion at once.
///
/// The stage's paper moves on Core Animation, not on SwiftUI's main-thread animation clock
/// (`PaperView`): the system's keyboard does tens of milliseconds of work on the main thread as
/// it goes down or comes up, and a main-thread animation cannot move while that runs. Core
/// Animation moves the layers in the render server, so the paper starts on the frame after the
/// tap whatever the main thread is doing.
struct SpringChannel: Equatable, Sendable {
    /// Media time (`CACurrentMediaTime`) the motion started at.
    var start: CFTimeInterval
    var from: Double
    var velocity: Double
    var target: Double
    /// 2π / duration.
    var omega: Double

    /// At rest on `value`.
    static func resting(_ value: Double, duration: Double) -> SpringChannel {
        SpringChannel(start: 0, from: value, velocity: 0, target: value, omega: 2 * .pi / duration)
    }

    /// How long a motion runs before it lands: from rest, a critically damped spring is within
    /// 0.05% of its distance after 1.6 durations (a tenth of a point on the longest move), and
    /// within a few hundredths of a percent from any state an interrupted motion leaves it in.
    /// The value then lands exactly on the target.
    static func settleTime(duration: Double) -> Double { 1.6 * duration }

    var settleTime: Double { Self.settleTime(duration: 2 * .pi / omega) }

    func value(at time: CFTimeInterval) -> Double {
        let t = time - start
        guard t > 0 else { return from }
        guard t < settleTime else { return target }
        let u0 = from - target
        let b = velocity + omega * u0
        return target + (u0 + b * t) * exp(-omega * t)
    }

    func velocityValue(at time: CFTimeInterval) -> Double {
        let t = time - start
        guard t > 0 else { return velocity }
        guard t < settleTime else { return 0 }
        let u0 = from - target
        let b = velocity + omega * u0
        return (velocity - omega * b * t) * exp(-omega * t)
    }

    func isMoving(at time: CFTimeInterval) -> Bool {
        time - start < settleTime && (from != target || velocity != 0)
    }

    /// The same value retargeted at `time`: it carries on from where it is, at the speed it has.
    func retargeted(to newTarget: Double, at time: CFTimeInterval, duration: Double) -> SpringChannel {
        SpringChannel(start: time, from: value(at: time), velocity: velocityValue(at: time), target: newTarget, omega: 2 * .pi / duration)
    }

    /// Jumps to `value`, at rest.
    func snapped(to value: Double, duration: Double) -> SpringChannel {
        .resting(value, duration: duration)
    }
}
