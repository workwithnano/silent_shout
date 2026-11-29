import SwiftUI
import Testing
import UIKit
@testable import SilentShout

/// Applies the stage's changes at once and holds the completions until the test finishes them,
/// so a test can see the stage mid-move and interrupt it.
@MainActor
final class RecordingStageAnimator: StageAnimating {
    private(set) var kinds: [StageAnimation] = []
    private var pending: [@MainActor () -> Void] = []

    func animate(_ kind: StageAnimation, _ changes: () -> Void, completion: @escaping @MainActor () -> Void) {
        kinds.append(kind)
        changes()
        pending.append(completion)
    }

    var pendingCount: Int { pending.count }

    /// Every animation so far reaches its end (in order, as SwiftUI calls them).
    func finishAll() {
        let completions = pending
        pending = []
        completions.forEach { $0() }
    }
}

@Suite("Shout stage")
@MainActor
struct ShoutStageTests {
    private func stage() -> (ShoutStage, RecordingStageAnimator) {
        let animator = RecordingStageAnimator()
        return (ShoutStage(animator: animator), animator)
    }

    @Test func startsFromTheCardOnlyOnce() {
        let (stage, animator) = stage()
        #expect(stage.isSettledInEditing)
        #expect(stage.start(side: .landscapeLeft))
        #expect(stage.phase == .shout(.landscapeLeft))
        #expect(stage.isMoving && !stage.isSignShown)
        #expect(!stage.start(side: .landscapeRight), "a second start does nothing")
        #expect(stage.phase == .shout(.landscapeLeft))
        animator.finishAll()
        #expect(stage.isSignShown)
        #expect(animator.kinds == [.move])
    }

    @Test func leavesOnlyWhileShoutingAndReportsWhenSettled() {
        let (stage, animator) = stage()
        var settled = 0
        stage.leave(.back) { settled += 1 }
        #expect(animator.pendingCount == 0, "nothing to leave")
        stage.start(side: .landscapeRight)
        animator.finishAll()
        stage.leave(.back) { settled += 1 }
        #expect(stage.phase == .editing)
        #expect(stage.isMoving && !stage.isSettledInEditing)
        stage.leave(.back) { settled += 1 }
        #expect(animator.pendingCount == 1, "a second leave while leaving does nothing")
        animator.finishAll()
        #expect(settled == 1)
        #expect(stage.isSettledInEditing)
    }

    /// Turning back mid-move reverses it: the start that interrupts a leave wins, and the
    /// interrupted leave's completion (and whatever it would have done) never runs.
    @Test func aStartDuringALeaveReversesIt() {
        let (stage, animator) = stage()
        stage.start(side: .landscapeLeft)
        animator.finishAll()
        var settled = false
        stage.leave(.upright) { settled = true }
        #expect(stage.start(side: .landscapeLeft), "allowed while the card is still settling")
        animator.finishAll()
        #expect(!settled, "the interrupted leave does not report settling")
        #expect(stage.isSignShown)
    }

    @Test func aLeaveDuringAStartReversesIt() {
        let (stage, animator) = stage()
        stage.start(side: .landscapeLeft)
        var settled = false
        stage.leave(.upright) { settled = true }
        #expect(stage.phase == .editing)
        animator.finishAll()
        #expect(settled)
        #expect(stage.isSettledInEditing)
    }

    @Test func halfTurnsOnlyWhileShoutingAndOnlyToTheOtherSide() {
        let (stage, animator) = stage()
        stage.turn(to: .landscapeRight)
        #expect(stage.phase == .editing)
        stage.start(side: .landscapeLeft)
        animator.finishAll()
        stage.turn(to: .landscapeLeft)
        #expect(animator.pendingCount == 0, "already that side")
        stage.turn(to: .landscapeRight)
        #expect(stage.side == .landscapeRight)
        #expect(stage.isMoving)
        animator.finishAll()
        #expect(stage.isSignShown)
    }

    /// A half turn during the start: only the latest move's end counts.
    @Test func onlyTheLatestMoveEndsTheMotion() {
        let (stage, animator) = stage()
        stage.start(side: .landscapeLeft)
        stage.turn(to: .landscapeRight)
        animator.finishAll()
        #expect(stage.isSignShown)
        #expect(stage.side == .landscapeRight)
    }

    @Test func reduceMotionFadesEverything() {
        let (stage, animator) = stage()
        stage.reducesMotion = true
        stage.start(side: .landscapeLeft)
        animator.finishAll()
        stage.turn(to: .landscapeRight)
        #expect(stage.side == .landscapeRight)
        #expect(animator.kinds.last == .fade, "a half turn cross-fades between the sides, no rotation")
        #expect(stage.isTurning, "the side going away stays up under the new one")
        animator.finishAll()
        #expect(!stage.isTurning)
        #expect(stage.isSignShown)
        stage.leave(.back)
        animator.finishAll()
        #expect(animator.kinds == [.fade, .fade, .fade])
    }

    @Test func sidesTurnTheRightWay() {
        #expect(SignSide.landscapeLeft.rotationDegrees == 90)
        #expect(SignSide.landscapeRight.rotationDegrees == -90)
        #expect(SignSide(device: .landscapeLeft) == .landscapeLeft)
        #expect(SignSide(device: .landscapeRight) == .landscapeRight)
        #expect(SignSide(device: .portrait) == nil)
        #expect(SignSide(device: .faceUp) == nil)
    }
}

@Suite("App navigation")
@MainActor
struct AppNavigationTests {
    private func navigation(orientation: UIDeviceOrientation = .portrait, onEditing: Bool = true) -> (AppNavigation, RecordingStageAnimator) {
        let animator = RecordingStageAnimator()
        let navigation = AppNavigation(stage: ShoutStage(animator: animator), animator: animator)
        if onEditing {
            navigation.showEditing()
            animator.finishAll()
        }
        navigation.deviceOrientationDidChange(orientation)
        return (navigation, animator)
    }

    @Test func shoutStartsOnlyFromEditingAndOnlyOnce() {
        let (navigation, animator) = navigation(onEditing: false)
        #expect(navigation.startShout(.done) == false, "not from Options")
        navigation.showEditing()
        #expect(navigation.startShout(.done))
        #expect(navigation.isShouting)
        #expect(navigation.startShout(.done) == false, "a second Done or turn does not start another")
        navigation.endShout()
        #expect(!navigation.isShouting)
        animator.finishAll()
        #expect(navigation.isShowingEditing, "ending the shout returns to Editing")
        #expect(navigation.startShout(.done), "and it can start again")
    }

    /// The Done key with the phone upright puts the sign on its side as the original did
    /// (interface landscape right, which is the sign for device landscape left); turning starts
    /// it on the side the phone is turned to.
    @Test func theSignStartsOnTheRightSide() {
        let (upright, _) = navigation(orientation: .portrait)
        upright.startShout(.done)
        #expect(upright.stage.side == .landscapeLeft)
        let (left, _) = navigation(orientation: .landscapeLeft)
        left.startShout(.turn)
        #expect(left.stage.side == .landscapeLeft)
        let (right, _) = navigation(orientation: .landscapeRight)
        right.startShout(.turn)
        #expect(right.stage.side == .landscapeRight)
        #expect(ShoutOrientationRule.side(for: .faceUp) == .landscapeLeft)
    }

    @Test func turningToTheOtherSideTurnsTheSign() {
        let (navigation, animator) = navigation(orientation: .landscapeLeft)
        navigation.startShout(.turn)
        animator.finishAll()
        navigation.deviceOrientationDidChange(.landscapeRight)
        #expect(navigation.stage.side == .landscapeRight)
        #expect(navigation.isShouting)
        navigation.deviceOrientationDidChange(.faceUp)
        #expect(navigation.stage.side == .landscapeRight, "face up changes nothing")
    }

    @Test func turningUprightAfterARotationStartLeaves() {
        let (navigation, _) = navigation(orientation: .landscapeLeft)
        #expect(navigation.startShout(.turn))
        navigation.deviceOrientationDidChange(.landscapeRight)
        #expect(navigation.isShouting)
        navigation.deviceOrientationDidChange(.portrait)
        #expect(!navigation.isShouting)
        #expect(navigation.screen == .editing)
    }

    @Test func doneKeyShoutStaysUpWhileThePhoneIsUpright() {
        let (navigation, _) = navigation(orientation: .portrait)
        #expect(navigation.startShout(.done))
        navigation.deviceOrientationDidChange(.faceUp)
        navigation.deviceOrientationDidChange(.portrait)
        #expect(navigation.isShouting)
        navigation.deviceOrientationDidChange(.landscapeLeft)
        navigation.deviceOrientationDidChange(.portrait)
        #expect(!navigation.isShouting)
    }

    @Test func eachShoutStartsTheRuleAfresh() {
        let (navigation, animator) = navigation(orientation: .landscapeLeft)
        navigation.startShout(.turn)
        navigation.endShout()
        animator.finishAll()
        navigation.deviceOrientationDidChange(.portrait)
        #expect(navigation.startShout(.done), "Done key, upright")
        navigation.deviceOrientationDidChange(.faceDown)
        navigation.deviceOrientationDidChange(.portrait)
        #expect(navigation.isShouting, "landscape from the previous shout is not remembered")
    }

    @Test func doubleBackReturnsToOptionsInOneMove() {
        let (navigation, animator) = navigation()
        navigation.startShout(.done)
        animator.finishAll()
        navigation.endShout(.doubleBack)
        #expect(!navigation.isShouting)
        #expect(navigation.isReturningToOptions)
        #expect(navigation.screen == .options, "the hand-off starts with the leave")
        #expect(navigation.startShout(.done) == false, "no new shout on the way to Options")
        animator.finishAll()
        #expect(navigation.isSettledInOptions)
        // Editing keeps the keyboard down until it is shown again.
        #expect(navigation.isReturningToOptions)
        navigation.showEditing()
        #expect(!navigation.isReturningToOptions)
    }

    @Test func backStaysOnEditing() {
        let (navigation, animator) = navigation()
        navigation.startShout(.done)
        var settled = false
        navigation.endShout(.back) { settled = true }
        animator.finishAll()
        #expect(settled)
        #expect(navigation.screen == .editing)
        #expect(!navigation.isReturningToOptions)
    }

    @Test func endingWhenNotShoutingDoesNothing() {
        let (navigation, animator) = navigation()
        navigation.endShout(.doubleBack)
        #expect(!navigation.isReturningToOptions)
        #expect(animator.pendingCount == 0)
        #expect(navigation.screen == .editing)
    }

    /// Messages: the shout leaves first; until the composer has gone no shout starts.
    @Test func noShoutWhileComposing() {
        let (navigation, animator) = navigation(orientation: .landscapeLeft)
        navigation.startShout(.turn)
        animator.finishAll()
        navigation.beginComposing()
        var settled = false
        navigation.endShout(.messages) { settled = true }
        animator.finishAll()
        #expect(settled)
        navigation.deviceOrientationDidChange(.landscapeRight)
        #expect(navigation.startShout(.turn) == false)
        navigation.endComposing()
        #expect(navigation.startShout(.turn))
    }

    // MARK: The hand-off between Options and Editing

    @Test func nextLiftsThePaperAndSettlesInEditing() {
        let (navigation, animator) = navigation(onEditing: false)
        #expect(navigation.isSettledInOptions)
        #expect(!navigation.isPaperLifted)
        navigation.showEditing()
        #expect(navigation.screen == .editing)
        #expect(navigation.isHandoffMoving)
        #expect(navigation.isPaperLifted)
        #expect(animator.kinds.last == .handoff)
        #expect(!navigation.isSettledInEditingScreen)
        animator.finishAll()
        #expect(navigation.isSettledInEditingScreen)
        #expect(navigation.isPaperLifted, "the card is the stage's while Editing shows")
    }

    @Test func backReturnsThePaperToItsRow() {
        let (navigation, animator) = navigation()
        var settled = false
        navigation.showOptions { settled = true }
        #expect(navigation.screen == .options)
        #expect(navigation.isPaperLifted, "still the stage's until it has landed")
        #expect(!settled)
        animator.finishAll()
        #expect(settled)
        #expect(navigation.isSettledInOptions)
        #expect(!navigation.isPaperLifted)
    }

    /// Either way can be reversed mid-flight; the interrupted move's completion is ignored.
    @Test func theHandoffReverses() {
        let (navigation, animator) = navigation(onEditing: false)
        navigation.showEditing()
        navigation.showOptions()
        #expect(navigation.screen == .options)
        navigation.showEditing()
        #expect(animator.kinds.suffix(3) == [.handoff, .handoff, .handoff])
        animator.finishAll()
        #expect(navigation.isSettledInEditingScreen)
        navigation.showEditing()
        #expect(animator.pendingCount == 0, "already there")
    }

    @Test func noReturnToOptionsDuringAShout() {
        let (navigation, animator) = navigation()
        navigation.startShout(.done)
        navigation.showOptions()
        #expect(navigation.screen == .editing)
        animator.finishAll()
        #expect(navigation.isShouting)
    }

    /// Double-back: the leave and the hand-off run together, one move from the sign to the row.
    @Test func doubleBackRunsTheLeaveAndTheHandoffTogether() {
        let (navigation, animator) = navigation()
        navigation.startShout(.done)
        animator.finishAll()
        var settled = false
        navigation.endShout(.doubleBack) { settled = true }
        #expect(animator.kinds.suffix(2) == [.move, .handoff])
        #expect(navigation.isHandoffMoving)
        animator.finishAll()
        #expect(settled)
        #expect(navigation.isSettledInOptions)
    }

    /// A drag from the leading edge of settled Editing counts as the back swipe; others do not.
    @Test func edgeSwipeCountsOnlyFromTheEdgeOfSettledEditing() {
        let (navigation, animator) = navigation(onEditing: false)
        navigation.dragEnded(start: CGPoint(x: 4, y: 300), translation: CGSize(width: 200, height: 10))
        #expect(navigation.edgeSwipeCount == 0, "not on Options")
        navigation.showEditing()
        navigation.dragEnded(start: CGPoint(x: 4, y: 300), translation: CGSize(width: 200, height: 10))
        #expect(navigation.edgeSwipeCount == 0, "not during the hand-off")
        animator.finishAll()
        navigation.dragEnded(start: CGPoint(x: 120, y: 300), translation: CGSize(width: 200, height: 10))
        navigation.dragEnded(start: CGPoint(x: 4, y: 300), translation: CGSize(width: 30, height: 0))
        navigation.dragEnded(start: CGPoint(x: 4, y: 300), translation: CGSize(width: 100, height: 160))
        #expect(navigation.edgeSwipeCount == 0, "mid-screen, too short, or mostly vertical")
        navigation.dragEnded(start: CGPoint(x: 4, y: 300), translation: CGSize(width: 200, height: 10))
        #expect(navigation.edgeSwipeCount == 1)
        navigation.startShout(.done)
        navigation.dragEnded(start: CGPoint(x: 4, y: 300), translation: CGSize(width: 200, height: 10))
        #expect(navigation.edgeSwipeCount == 1, "not during a shout")
    }

    @Test func reduceMotionCrossFades() {
        let (navigation, animator) = navigation(onEditing: false)
        navigation.reducesMotion = true
        navigation.showEditing()
        #expect(animator.kinds.last == .fade)
        #expect(!navigation.isPaperLifted, "the row keeps its photograph; the screens cross-fade")
    }

    @Test func recordsDeviceOrientation() {
        let navigation = AppNavigation(stage: ShoutStage(animator: RecordingStageAnimator()), animator: RecordingStageAnimator())
        #expect(navigation.deviceOrientation == .unknown)
        navigation.deviceOrientationDidChange(.landscapeLeft)
        #expect(navigation.deviceOrientation == .landscapeLeft)
    }

    @Test func onlyLandscapeStartsTheShout() {
        #expect(ShoutOrientationRule.startsShout(.landscapeLeft))
        #expect(ShoutOrientationRule.startsShout(.landscapeRight))
        for orientation: UIDeviceOrientation in [.portrait, .portraitUpsideDown, .faceUp, .faceDown, .unknown] {
            #expect(!ShoutOrientationRule.startsShout(orientation))
        }
        #expect(ShoutOrientationRule.leavesShout(.portrait))
        for orientation: UIDeviceOrientation in [.landscapeLeft, .landscapeRight, .portraitUpsideDown, .faceUp, .faceDown, .unknown] {
            #expect(!ShoutOrientationRule.leavesShout(orientation))
        }
    }
}
