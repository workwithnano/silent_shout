import Combine
import OSLog
import SwiftUI
import UIKit

/// Screens pushed on top of Options (the root). `editing` is the stage: Editing and the shout.
enum AppRoute: Hashable, Sendable {
    case editing
}

/// Where the user is, shared through the environment so any screen can move them: the
/// navigation stack's path (Options pushes the stage, whose card is Editing; double-back pops
/// straight to Options), the stage (`ShoutStage`: the card or the sign), and the physical device
/// orientation, which starts the shout, turns it and leaves it.
///
/// The interface is portrait for the app's whole life (DESIGN.md, "The stage"): nothing here
/// asks the system to rotate. The app turns its own content from device-orientation
/// notifications, as the system Camera does.
@Observable
@MainActor
final class AppNavigation {
    var path: [AppRoute] = []

    /// The card and the sign: one place, one source of truth for where the paper is.
    let stage: ShoutStage

    /// The physical orientation of the phone, from `UIDevice` notifications (see `RootView`).
    private(set) var deviceOrientation: UIDeviceOrientation = .unknown

    /// Set by double-back: the sign is settling back and Options comes next, so Editing must
    /// not take the keyboard back in between. Cleared the next time Editing is shown.
    private(set) var isReturningToOptions = false

    /// True while a save to the photo library is in progress or its alert is up (both may show
    /// a system alert, which appears in portrait). Turning the phone upright does not leave the
    /// shout meanwhile; the rule is checked again when the cover goes (`ShoutLeaveRule`). The
    /// inline export buttons do not cover the shout, and the Messages composer comes up only
    /// after the shout has left, so neither needs this.
    private(set) var isShoutCovered = false

    /// True from "Send in iMessage" until the composer has been dismissed: no new shout starts
    /// and Editing leaves the keyboard down until it is gone.
    private(set) var isComposing = false

    /// Decides when turning the phone upright leaves the shout (see `ShoutLeaveRule`).
    private var leaveRule: ShoutLeaveRule?

    init(stage: ShoutStage = ShoutStage()) {
        self.stage = stage
    }

    var isShowingEditing: Bool { path.last == .editing }

    /// True while the shout is up or on its way up (the original's `shouting`).
    var isShouting: Bool { stage.isShouting }

    func showEditing() {
        isReturningToOptions = false
        path.append(.editing)
    }

    func popToOptions() {
        path.removeAll()
    }

    func pop() {
        _ = path.popLast()
    }

    /// The single entry point for starting the shout (Done key or turning the phone on its side
    /// on Editing). Callers save the text first (PLAN ruling 9). The card turns and grows into
    /// the sign: on the side the phone is turned to, or, from the Done key with the phone
    /// upright, on its side as the original showed it (`ShoutOrientationRule.side(for:)`).
    /// Does nothing, and returns false, if a shout is already up, Editing is not the visible
    /// screen (the original's `visibleViewController != NULL` check), double-back is on its way
    /// to Options, or the composer is up. A start while the sign is still settling back reverses
    /// that move.
    @discardableResult
    func startShout(_ reason: ShoutStartReason) -> Bool {
        guard !stage.isShouting, isShowingEditing, !isReturningToOptions, !isComposing else { return false }
        ShoutLog.logger.log("shout: start requested (\(reason.rawValue, privacy: .public), device \(ShoutOrientationRule.name(of: self.deviceOrientation), privacy: .public))")
        leaveRule = ShoutLeaveRule(startOrientation: deviceOrientation)
        isShoutCovered = false
        return stage.start(side: ShoutOrientationRule.side(for: deviceOrientation))
    }

    /// Leaves the shout: the sign turns back and settles into the card. Back (one step), turning
    /// upright and Messages stay on Editing, which takes the keyboard back as the card settles.
    /// Double-back pops to Options once the card has settled, as the original popped in the
    /// dismissal's completion. `settled` runs then too.
    func endShout(_ reason: ShoutLeaveReason = .back, settled: (@MainActor () -> Void)? = nil) {
        guard stage.isShouting else { return }
        leaveRule = nil
        isShoutCovered = false
        if reason == .doubleBack { isReturningToOptions = true }
        stage.leave(reason) { [weak self] in
            if reason == .doubleBack { self?.popToOptions() }
            settled?()
        }
    }

    /// Stores the phone's orientation and, while the shout is up, leaves it when the phone is
    /// turned upright (the original's `didRotate:` on the shout, with `ShoutLeaveRule`) or turns
    /// the sign a half turn when the phone goes from one side to the other. Starting the shout
    /// by turning is Editing's (it saves the text first).
    func deviceOrientationDidChange(_ orientation: UIDeviceOrientation) {
        deviceOrientation = orientation
        guard stage.isShouting, var rule = leaveRule else { return }
        let leaves = rule.shouldLeave(after: orientation)
        leaveRule = rule
        if leaves {
            if !isShoutCovered { endShout(.upright) }
        } else if let side = SignSide(device: orientation) {
            stage.turn(to: side)
        }
    }

    /// Called by the stage as a save starts or its alert shows, and when that has gone. On
    /// uncovering, the leave rule is applied to the phone's orientation now: turned upright
    /// (after having been on its side) meanwhile, the shout leaves as the alert closes.
    func setShoutCovered(_ covered: Bool) {
        guard stage.isShouting, covered != isShoutCovered else { return }
        isShoutCovered = covered
        if !covered, leaveRule?.leavesOnUncover(currentOrientation: deviceOrientation) == true {
            endShout(.upright)
        }
    }

    /// "Send in iMessage" chosen: the shout leaves and the composer will come up over Editing.
    func beginComposing() {
        isComposing = true
    }

    /// The composer has gone (or could not be presented): Editing takes the keyboard back.
    func endComposing() {
        isComposing = false
    }
}

/// Which physical orientations start or leave the shout (SPEC.md section 1). Face up, face
/// down, upside down and unknown do nothing on any screen.
enum ShoutOrientationRule {
    /// Turning the phone to either landscape on Editing starts the shout.
    static func startsShout(_ orientation: UIDeviceOrientation) -> Bool {
        orientation == .landscapeLeft || orientation == .landscapeRight
    }

    /// Turning it back upright on the shout returns to Editing, subject to `ShoutLeaveRule`.
    static func leavesShout(_ orientation: UIDeviceOrientation) -> Bool {
        orientation == .portrait
    }

    /// The side the sign faces when the shout starts: upright for the landscape the phone is
    /// held in, or, with the phone upright (the Done key), on its side as the original forced
    /// interface landscape right, which is the sign for device landscape left.
    static func side(for device: UIDeviceOrientation) -> SignSide {
        SignSide(device: device) ?? .landscapeLeft
    }

    /// A short name for the log (no user content).
    static func name(of orientation: UIDeviceOrientation) -> String {
        switch orientation {
        case .portrait: "portrait"
        case .portraitUpsideDown: "upsideDown"
        case .landscapeLeft: "landscapeLeft"
        case .landscapeRight: "landscapeRight"
        case .faceUp: "faceUp"
        case .faceDown: "faceDown"
        default: "unknown"
        }
    }
}

/// When the shout leaves because the phone is turned upright (SPEC.md section 1, "Leaving the
/// Shout"), with the Done-key case handled:
///
/// The shout leaves on a device-orientation change to portrait **only after the phone has been
/// seen in a landscape orientation since the shout started** (it was landscape when the shout
/// started, or has turned to either landscape since). A shout started by the Done key with the
/// phone upright therefore stays up until the phone has been turned to landscape and back.
/// Face up, face down, upside down and unknown neither leave nor reset that memory. The
/// toolbar's back buttons leave at any time.
///
/// While a save is in progress or its alert is up (`AppNavigation.isShoutCovered`), turning
/// upright does not leave; when the cover goes the rule is applied to the orientation the phone
/// is in then (`leavesOnUncover`).
struct ShoutLeaveRule: Equatable, Sendable {
    private(set) var hasBeenLandscape: Bool

    init(startOrientation: UIDeviceOrientation) {
        hasBeenLandscape = ShoutOrientationRule.startsShout(startOrientation)
    }

    /// Feeds one orientation change; true when the shout should leave.
    mutating func shouldLeave(after orientation: UIDeviceOrientation) -> Bool {
        if ShoutOrientationRule.startsShout(orientation) {
            hasBeenLandscape = true
            return false
        }
        return ShoutOrientationRule.leavesShout(orientation) && hasBeenLandscape
    }

    /// Whether the shout should leave when whatever covered it goes, with the phone now in
    /// `currentOrientation`: upright, after having been on its side. While covered, changes
    /// are still fed to `shouldLeave(after:)` so the landscape memory stays current.
    func leavesOnUncover(currentOrientation: UIDeviceOrientation) -> Bool {
        ShoutOrientationRule.leavesShout(currentOrientation) && hasBeenLandscape
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // The original turned these on in Editing's viewDidLoad; they are cheap, so they run
        // for the app's lifetime and `RootView` forwards them to `AppNavigation`.
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        return true
    }
}

/// The app's root: a navigation stack with the system bar hidden, as the original hid
/// `UINavigationController`'s bar, starting on Options. Editing and the shout are one screen
/// pushed on it, the stage (`StageView`).
struct RootView: View {
    @State private var navigation = AppNavigation()

    var body: some View {
        NavigationStack(path: $navigation.path) {
            OptionsView()
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .editing: StageView()
                    }
                }
        }
        // The one place device orientation changes enter the app.
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            navigation.deviceOrientationDidChange(UIDevice.current.orientation)
        }
        .environment(navigation)
        .preferredColorScheme(.dark)
    }
}
