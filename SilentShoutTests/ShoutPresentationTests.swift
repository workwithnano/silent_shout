import SwiftUI
import Testing
import UIKit
@testable import SilentShout

/// Records what `AppNavigation` asks of its presenter.
@MainActor
private final class RecordingShoutPresenter: ShoutPresenting {
    var presented: [UIInterfaceOrientation] = []
    var left: [ShoutLeaveReason] = []

    func presentShout(orientation: UIInterfaceOrientation) { presented.append(orientation) }
    func leaveShout(reason: ShoutLeaveReason) { left.append(reason) }
}

/// Issue #4: every exit reaches the presenter straight from `AppNavigation`, in the same call,
/// with no SwiftUI update in between (the root view that used to drive the dismissal is covered
/// by the shout while it is up).
@Suite("Shout presenter calls")
@MainActor
struct ShoutPresenterCallTests {
    private func shouting(from orientation: UIDeviceOrientation) -> (AppNavigation, RecordingShoutPresenter) {
        let presenter = RecordingShoutPresenter()
        let navigation = AppNavigation(presenter: presenter)
        navigation.showEditing()
        navigation.deviceOrientationDidChange(orientation)
        #expect(navigation.startShout())
        return (navigation, presenter)
    }

    @Test func startPresentsOnce() {
        let (navigation, presenter) = shouting(from: .landscapeLeft)
        #expect(presenter.presented.count == 1)
        #expect(!navigation.startShout())
        #expect(presenter.presented.count == 1, "a refused start presents nothing")
        #expect(presenter.left.isEmpty)
    }

    @Test func backLeavesAtOnce() {
        let (navigation, presenter) = shouting(from: .landscapeLeft)
        navigation.endShout(.back)
        #expect(presenter.left == [.back])
        navigation.endShout(.back)
        #expect(presenter.left == [.back], "a second press while leaving does nothing")
    }

    @Test func doubleBackLeavesAtOnceAndPopsAfterTheDismissal() {
        let (navigation, presenter) = shouting(from: .landscapeRight)
        navigation.shoutPresentationDidChange(onScreen: true)
        navigation.endShout(.doubleBack)
        #expect(presenter.left == [.doubleBack])
        #expect(navigation.path == [.editing])
        navigation.shoutPresentationDidChange(onScreen: false)
        #expect(navigation.path.isEmpty)
    }

    @Test func turningUprightLeavesAtOnce() {
        let (navigation, presenter) = shouting(from: .landscapeLeft)
        navigation.deviceOrientationDidChange(.landscapeRight)
        #expect(presenter.left.isEmpty)
        navigation.deviceOrientationDidChange(.portrait)
        #expect(presenter.left == [.upright])
    }

    @Test func uprightUnderACoverLeavesWhenUncovered() {
        let (navigation, presenter) = shouting(from: .landscapeLeft)
        navigation.setShoutCovered(true)
        navigation.deviceOrientationDidChange(.portrait)
        #expect(presenter.left.isEmpty, "not while the sheet or composer is up")
        navigation.setShoutCovered(false)
        #expect(presenter.left == [.upright])
    }

    @Test func aFailedPresentationStopsTheShout() {
        let (navigation, _) = shouting(from: .landscapeLeft)
        navigation.shoutPresentationFailed()
        #expect(!navigation.isShouting)
        #expect(!navigation.isShoutOnScreen)
        #expect(navigation.startShout(), "and a new one can start")
    }
}

/// The safety net in `ShoutHostingController.leave`: the shout dissolves exactly once, after
/// the rotation normally, and anyway when the rotation does not come.
@Suite("Shout leave sequence")
struct ShoutLeaveSequenceTests {
    @Test func dismissesOnceTheRotationFinishes() {
        var sequence = ShoutLeaveSequence()
        sequence.rotationBegan()
        let r1 = sequence.startLimitPassed()
        #expect(!r1, "a rotation under way is waited for")
        let r2 = sequence.rotationFinished()
        #expect(r2)
        #expect(sequence.outcome == .rotated)
        let r3 = sequence.finishLimitPassed()
        #expect(!r3, "and only once")
        let r4 = sequence.refused()
        #expect(!r4)
    }

    @Test func dismissesWhenNoRotationBegins() {
        var sequence = ShoutLeaveSequence()
        let r5 = sequence.startLimitPassed()
        #expect(r5)
        #expect(sequence.outcome == .timedOut)
        let r6 = sequence.rotationFinished()
        #expect(!r6, "a late rotation does not dismiss again")
        let r7 = sequence.finishLimitPassed()
        #expect(!r7)
    }

    @Test func dismissesWhenABegunRotationNeverFinishes() {
        var sequence = ShoutLeaveSequence()
        sequence.rotationBegan()
        let r8 = sequence.startLimitPassed()
        #expect(!r8)
        let r9 = sequence.finishLimitPassed()
        #expect(r9)
        #expect(sequence.outcome == .timedOut)
    }

    @Test func dismissesWhenTheSystemRefuses() {
        var sequence = ShoutLeaveSequence()
        let r10 = sequence.refused()
        #expect(r10)
        #expect(sequence.outcome == .refused)
        let r11 = sequence.startLimitPassed()
        #expect(!r11)
    }

    @Test func limitsAreShort() {
        #expect(ShoutLeaveSequence.rotationStartLimit < ShoutLeaveSequence.rotationFinishLimit)
        #expect(ShoutLeaveSequence.rotationFinishLimit <= .seconds(1))
    }
}
