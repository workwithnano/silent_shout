import OSLog
import SwiftUI
import UIKit

/// Which way the sign faces: the device orientation it reads upright in. The app's interface is
/// portrait for its whole life (DESIGN.md, "The stage"), so the sign is the paper turned a
/// quarter turn inside the portrait screen.
///
/// - `landscapeLeft`: the phone turned with its top to the left (home indicator on the right).
///   The sign is turned a quarter turn clockwise (+90°); the Dynamic Island is at its leading
///   edge. This is also the side a Done-key shout appears on with the phone upright: the
///   original forced interface landscape right, which is this.
/// - `landscapeRight`: the other way; a quarter turn anticlockwise (-90°), the Dynamic Island at
///   its trailing edge.
enum SignSide: String, Sendable, Equatable, CaseIterable {
    case landscapeLeft
    case landscapeRight

    init?(device: UIDeviceOrientation) {
        switch device {
        case .landscapeLeft: self = .landscapeLeft
        case .landscapeRight: self = .landscapeRight
        default: return nil
        }
    }

    /// The sign's turn on screen, degrees, clockwise positive (SwiftUI's `rotationEffect`).
    var rotationDegrees: Double {
        switch self {
        case .landscapeLeft: 90
        case .landscapeRight: -90
        }
    }
}

/// Why the shout started, for the log.
enum ShoutStartReason: String, Sendable {
    /// The phone turned on its side on Editing.
    case turn
    /// The Done key.
    case done
}

/// Why the shout is leaving, for the log (SPEC.md section 1, "Leaving the Shout").
enum ShoutLeaveReason: String, Sendable {
    /// The back (one step) button: back to Editing.
    case back
    /// The double-back button: back to Options.
    case doubleBack = "double-back"
    /// The phone turned upright (`ShoutLeaveRule`), or uncovered while upright.
    case upright
    /// "Send in iMessage": the sign settles into the card, then the composer comes up over
    /// Editing (the composer only comes in portrait).
    case messages
}

/// The shout's log: a few lines per shout (start requested and why, sign shown, leave requested
/// and why, settled back), kept in release builds so a device's log can say where a shout got
/// stuck (issue #4). Never the message, the photo or anything else the user typed or chose.
///
/// Read it from a phone with Console.app, or from the simulator with
/// `xcrun simctl spawn <udid> log show --predicate 'subsystem == "com.corduroying.silentshout" AND category == "shout"'`.
enum ShoutLog {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.corduroying.silentshout", category: "shout")

    /// When the last move was asked for (a tap, the Done key, a turn), so the paper can log how
    /// long it took to start moving ("paper moving after N ms"): on a phone this should be a frame
    /// or two; the simulator adds a little.
    @MainActor static var moveRequestedAt: CFTimeInterval?

    @MainActor static func moveRequested() {
        moveRequestedAt = CACurrentMediaTime()
    }

    @MainActor static func paperStarted() {
        guard let requested = moveRequestedAt else { return }
        moveRequestedAt = nil
        let milliseconds = Int(((CACurrentMediaTime() - requested) * 1000).rounded())
        logger.log("shout: paper moving after \(milliseconds, privacy: .public) ms")
    }
}

/// How the stage animates a change of phase. The app uses SwiftUI's own animations
/// (`SwiftUIStageAnimator`); unit tests swap in a recorder that completes on demand.
@MainActor
protocol StageAnimating {
    /// Applies `changes` inside an animation of `kind`, then calls `completion` once that
    /// animation is logically complete. An animation interrupted by a later one still calls its
    /// completion; the stage ignores completions that are no longer current.
    func animate(_ kind: StageAnimation, _ changes: () -> Void, completion: @escaping @MainActor () -> Void)
}

/// The stage's motions (DESIGN.md principle 3: springs, short, little or no bounce, interruptible;
/// the curves themselves are in `Motion`).
enum StageAnimation: Equatable, Sendable {
    /// Card to sign or sign to card, or a half turn: one spring for position, size and turn.
    case move
    /// Reduce Motion: a short cross-fade between the card and the sign, no movement.
    case fade
    /// Options to Editing and back: the paper moves between its row and the card.
    case handoff

    var animation: Animation {
        switch self {
        case .move: Motion.stage
        case .fade: Motion.fade
        case .handoff: Motion.handoff
        }
    }

    /// When the move counts as finished. The paper itself moves on Core Animation
    /// (`PaperView`), on the same springs (`SpringChannel`), so this is a time, not SwiftUI's
    /// completion. The stage's own moves are done when the spring is logically complete (its
    /// duration; nothing is swapped at their ends, and the keyboard or double-back may follow at
    /// once). The hand-off swaps the row's photograph and the card, so it waits until the paper
    /// has landed exactly (`SpringChannel.settleTime`), plus a frame.
    var completionDelay: Double {
        switch self {
        case .move: Motion.stageDuration
        case .fade: Motion.fadeDuration
        case .handoff: SpringChannel.settleTime(duration: Motion.handoffDuration) + 1.0 / 60
        }
    }
}

struct SwiftUIStageAnimator: StageAnimating {
    func animate(_ kind: StageAnimation, _ changes: () -> Void, completion: @escaping @MainActor () -> Void) {
        withAnimation(kind.animation, changes)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(kind.completionDelay))
            completion()
        }
    }
}

/// The stage: Editing and the shout as one place (DESIGN.md, "The stage"). One source of truth
/// for where the paper is: `phase` says what the stage is moving to (the card in Editing, or
/// the sign on one side), and `isMoving` says the move has not finished yet. Views derive all
/// geometry from these two through `StageLayout`; SwiftUI's spring does the in-between, so a
/// change of phase mid-move reverses smoothly from wherever the paper is.
///
/// Guards: `start` only from the card (a second Done or turn during a shout does nothing);
/// `leave` and `turn` only while shouting. A start while the sign is still settling back is
/// allowed: it reverses the move (that is what interruptible means here). `AppNavigation` adds
/// the rules that need navigation (Editing must be the top screen, nothing pending).
@Observable
@MainActor
final class ShoutStage {
    enum Phase: Equatable, Sendable {
        case editing
        case shout(SignSide)
    }

    /// Where the paper is going: the card, or the sign on a side.
    private(set) var phase: Phase = .editing

    /// True from a change of phase (or side) until its animation is logically complete.
    private(set) var isMoving = false

    /// Reduce Motion: starting and leaving cross-fade instead of moving (`StageAnimation.fade`).
    var reducesMotion = false

    @ObservationIgnored private let animator: any StageAnimating
    /// Counts changes of phase, so a completion from an interrupted move is ignored.
    @ObservationIgnored private var generation = 0

    init(animator: any StageAnimating = SwiftUIStageAnimator()) {
        self.animator = animator
    }

    /// The shout is up or on its way up (the original's `shouting`).
    var isShouting: Bool { phase != .editing }

    var side: SignSide? {
        if case .shout(let side) = phase { side } else { nil }
    }

    /// The sign is up and still: the move (or half turn) has finished.
    var isSignShown: Bool { isShouting && !isMoving }

    /// A half turn is under way: the sign was up and is turning to the other side (the status
    /// bar and home indicator stay hidden through it).
    var isTurning: Bool { isShouting && isMoving && moveStartedOnSign }

    /// The current move began with the sign up (a half turn), not from the card.
    private var moveStartedOnSign = false

    /// The card is back in Editing and still.
    var isSettledInEditing: Bool { phase == .editing && !isMoving }

    /// Starts the shout: the card turns and grows into the sign on `side`. Returns false, doing
    /// nothing, while a shout is already up or on its way.
    @discardableResult
    func start(side: SignSide) -> Bool {
        guard phase == .editing else { return false }
        move(to: .shout(side)) {
            ShoutLog.logger.log("shout: sign shown")
        }
        return true
    }

    /// Turns the sign to the other side (a half turn), keeping the shout up.
    func turn(to side: SignSide) {
        guard isShouting, self.side != side else { return }
        // Under Reduce Motion this is a cross-fade between the two sides (`StageAnimation.fade`).
        move(to: .shout(side)) {}
    }

    /// Leaves the shout: the sign turns back and settles into the card. `settled` runs once the
    /// card is back and still, unless something else moved the stage first.
    func leave(_ reason: ShoutLeaveReason, settled: (@MainActor () -> Void)? = nil) {
        guard isShouting else { return }
        ShoutLog.logger.log("shout: leave requested (\(reason.rawValue, privacy: .public))")
        move(to: .editing) {
            ShoutLog.logger.log("shout: settled back")
            settled?()
        }
    }

    private func move(to target: Phase, completion: @escaping @MainActor () -> Void) {
        generation += 1
        let current = generation
        ShoutLog.moveRequested()
        let fromSign = phase != .editing && !isMoving
        animator.animate(reducesMotion ? .fade : .move, {
            moveStartedOnSign = fromSign
            phase = target
            isMoving = true
        }, completion: { [weak self] in
            guard let self, self.generation == current else { return }
            self.isMoving = false
            completion()
        })
    }
}
