import Combine
import OSLog
import SwiftUI
import UIKit

/// The two places on the root: Options, and the stage (Editing and the shout).
enum AppScreen: String, Sendable {
    case options
    case editing
}

/// Where the paper the hand-off lifts sits in the Background row: which page (a paper, or the
/// photo print), and its frame on screen. Options reports it; the stage draws the hand-off from it.
struct RowPaper: Equatable, Sendable {
    var page: Int
    var frame: CGRect
    /// Screen points per art point in the row (the photographs are drawn at this scale).
    var artScale: CGFloat
    /// The row's art frame on screen (the whole 200x100 photograph, of which `frame` is the paper).
    var artFrame: CGRect
}

/// Where the user is, shared through the environment so any screen can move them: the screen
/// (Options, or the stage whose card is Editing) and the hand-off between them, the stage
/// (`ShoutStage`: the card or the sign), and the physical device orientation, which starts the
/// shout, turns it and leaves it.
///
/// Options and the stage are layered on one root (`RootView`); there is no navigation push.
/// Going to Editing, the chosen paper lifts from the Background row and becomes the card
/// (`PaperView` draws it on Core Animation, its target set by `screen`) while Options fades back;
/// going back reverses it and the paper lands in its row.
///
/// The interface is portrait for the app's whole life (DESIGN.md, "The stage"): nothing here
/// asks the system to rotate. The app turns its own content from device-orientation
/// notifications, as the system Camera does.
@Observable
@MainActor
final class AppNavigation {
    /// Where the user is going: Options or Editing. Changing it starts the hand-off.
    private(set) var screen: AppScreen = .options

    /// True from a change of `screen` until the hand-off has finished (its spring has come to
    /// rest; the row's photograph and the card swap places only then, so the swap is exact).
    private(set) var isHandoffMoving = false

    /// The paper in the Background row (`OptionsView` keeps it current).
    var rowPaper: RowPaper?

    /// Options' own state: where the Background row rests once the user has moved it (nil:
    /// where the settings put it), and whether help is showing.
    var optionsTexturePage: Int?
    var showsHelp = false

    /// Reduce Motion: the hand-off is a short cross-fade instead of the move.
    var reducesMotion = false

    /// The window's size, points (portrait, never changed by the keyboard). The sign is this
    /// turned on its side.
    var screenSize: CGSize = .zero

    /// The photo print as drawn, shared by Options and the hand-off.
    @ObservationIgnored let printArt = PrintArtCache()

    /// Counts drags from the screen's leading edge (`StageView`); Editing goes back to Options
    /// on each, as a navigation stack's back swipe did (it saves the text first).
    private(set) var edgeSwipeCount = 0

    /// How far from the leading edge a drag must start, and how far it must go, to count.
    static let edgeSwipeStartWidth: CGFloat = 24
    static let edgeSwipeDistance: CGFloat = 60

    /// A drag ended on Editing's table: counts as the back swipe when it started at the leading edge
    /// and went mostly rightwards, far enough, while Editing is settled.
    func dragEnded(start: CGPoint, translation: CGSize) {
        guard isSettledInEditingScreen, !stage.isShouting,
              start.x <= Self.edgeSwipeStartWidth,
              translation.width > Self.edgeSwipeDistance,
              abs(translation.height) < translation.width else { return }
        edgeSwipeCount += 1
    }

    @ObservationIgnored private let animator: any StageAnimating
    @ObservationIgnored private var handoffGeneration = 0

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

    init(stage: ShoutStage = ShoutStage(), animator: any StageAnimating = SwiftUIStageAnimator()) {
        self.stage = stage
        self.animator = animator
    }

    /// Editing is the screen (or the hand-off is on its way there).
    var isShowingEditing: Bool { screen == .editing }

    /// Editing is the screen and the hand-off has finished.
    var isSettledInEditingScreen: Bool { screen == .editing && !isHandoffMoving }

    /// Options is the screen and the hand-off has finished.
    var isSettledInOptions: Bool { screen == .options && !isHandoffMoving }

    /// The row's photograph is off the row: the stage draws the paper (in the hand-off or as
    /// the card). Under Reduce Motion the row keeps it and Options cross-fades with the stage.
    var isPaperLifted: Bool { !reducesMotion && !isSettledInOptions }

    /// True while the shout is up or on its way up (the original's `shouting`).
    var isShouting: Bool { stage.isShouting }

    /// Next: the paper lifts from its row and becomes the Editing card. Allowed during a
    /// hand-off back to Options, which it reverses.
    func showEditing() {
        guard screen == .options else { return }
        isReturningToOptions = false
        moveHandoff(to: .editing)
    }

    /// Back to Options: the card returns to its row. Allowed while the paper is the card (not
    /// during a shout) and during a hand-off to Editing, which it reverses.
    func showOptions(settled: (@MainActor () -> Void)? = nil) {
        guard screen == .editing, !stage.isShouting else { return }
        moveHandoff(to: .options, settled: settled)
    }

    private func moveHandoff(to target: AppScreen, settled: (@MainActor () -> Void)? = nil) {
        handoffGeneration += 1
        let current = handoffGeneration
        ShoutLog.moveRequested()
        ShoutLog.logger.log("handoff: to \(target.rawValue, privacy: .public)")
        animator.animate(reducesMotion ? .fade : .handoff, {
            screen = target
            isHandoffMoving = true
        }, completion: { [weak self] in
            guard let self, self.handoffGeneration == current else { return }
            ShoutLog.logger.log("handoff: settled on \(target.rawValue, privacy: .public)")
            self.isHandoffMoving = false
            settled?()
        })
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
    /// Double-back runs the hand-off back to Options together with the leave (one move from the
    /// sign to the row; the original popped in the dismissal's completion). `settled` runs once
    /// the sign has settled.
    func endShout(_ reason: ShoutLeaveReason = .back, settled: (@MainActor () -> Void)? = nil) {
        guard stage.isShouting else { return }
        leaveRule = nil
        isShoutCovered = false
        stage.leave(reason) {
            settled?()
        }
        if reason == .doubleBack {
            // One continuous move: the hand-off back to the row starts with the leave, so the
            // sign turns and shrinks straight into its place in the Background row, becoming
            // the card's picture and then the row's on the way, with no stop at the card.
            isReturningToOptions = true
            showOptions()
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

/// The app's root: the table, Options, and the stage layered on it (DESIGN.md, "One continuous
/// space"). Nothing is pushed; `AppNavigation.screen` says which is in front, and the hand-off
/// moves the chosen paper between them. The table is drawn once, here, so it is continuous
/// behind both.
struct RootView: View {
    @State private var navigation = AppNavigation()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Reduce Motion, or the UI tests' stand-in for it.
    private var reducesMotion: Bool {
        #if DEBUG
        if UITestHooks.reducesMotion { return true }
        #endif
        return reduceMotion
    }

    var body: some View {
        ZStack {
            WindowSizeReader { navigation.screenSize = $0 }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            MainBackground()
            // Always in the tree, so its rows keep their places and pages through the hand-off
            // (re-created under the keyboard, the rows would start shifted and scroll back);
            // hidden from touches and VoiceOver while Editing is in front.
            OptionsView()
            StageView()
        }
        #if DEBUG
        .overlay(alignment: .topLeading) {
            // A few points in the corner, not a full-screen container, so it never stands in
            // front of the sign in the accessibility order.
            if UITestHooks.showsShoutState {
                ShoutStateProbe(navigation: navigation)
            }
        }
        #endif
        // The one place device orientation changes enter the app.
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            navigation.deviceOrientationDidChange(UIDevice.current.orientation)
        }
        .onAppear {
            navigation.reducesMotion = reducesMotion
            navigation.stage.reducesMotion = reducesMotion
        }
        .onChange(of: reduceMotion) { _, _ in
            navigation.reducesMotion = reducesMotion
            navigation.stage.reducesMotion = reducesMotion
        }
        .environment(navigation)
        .preferredColorScheme(.dark)
    }
}

/// Reports the window's size: the whole screen, whatever the keyboard or the safe areas do. (A
/// geometry reader that ignores the safe areas still reports a shorter frame for an update while
/// the keyboard changes, which once made the stage render the sign at the wrong size.)
struct WindowSizeReader: UIViewRepresentable {
    let onChange: (CGSize) -> Void

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = onChange
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.onChange = onChange
    }

    final class ReaderView: UIView {
        var onChange: ((CGSize) -> Void)?
        private var reported: CGSize?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
            // After the size has been handed on (the card's place is worked out from the
            // keyboard's frame, which the warming reports).
            if let window { DispatchQueue.main.async { KeyboardWarmer.warm(in: window) } }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        private func report() {
            guard let size = window?.bounds.size, size != reported, size.width > 0 else { return }
            reported = size
            let onChange = onChange
            // Not during SwiftUI's own update.
            DispatchQueue.main.async { onChange?(size) }
        }
    }
}

/// The first time a process brings up the keyboard, the system loads its layouts and input modes
/// on the main thread: half a second in the simulator. Done during launch, behind the launch
/// screen, that cost never lands on the first tap on Next (where it held up everything SwiftUI
/// animates around the paper). The field comes up and goes down within one turn of the run loop,
/// so nothing is ever seen.
@MainActor
enum KeyboardWarmer {
    private static var warmed = false

    static func warm(in window: UIWindow) {
        guard !warmed else { return }
        warmed = true
        let field = UITextField(frame: CGRect(x: -200, y: -200, width: 20, height: 20))
        // The same traits as the message field, so the same keyboard is loaded.
        field.keyboardAppearance = .dark
        field.autocapitalizationType = .sentences
        field.autocorrectionType = .yes
        field.returnKeyType = .done
        field.isAccessibilityElement = false
        window.addSubview(field)
        field.becomeFirstResponder()
        field.resignFirstResponder()
        field.removeFromSuperview()
    }

    // The keyboard's top edge, remembered from the last time it came up on this screen size, so
    // the hand-off knows where the card will rest before the keyboard has said so (the warming
    // above happens too fast for the keyboard to report its frame).
    private static let topKey = "stage.keyboardTop"
    private static let screenKey = "stage.keyboardScreenHeight"

    /// The iPhone keyboard's height in portrait (the iPhone 17 Pro's, home indicator included),
    /// for the very first hand-off after installing, before any keyboard has been seen.
    static let typicalHeight: CGFloat = 328

    static func keyboardTop(screenHeight: CGFloat) -> CGFloat? {
        let defaults = UserDefaults.standard
        guard defaults.double(forKey: screenKey) == Double(screenHeight), defaults.object(forKey: topKey) != nil else { return nil }
        return CGFloat(defaults.double(forKey: topKey))
    }

    static func remember(keyboardTop top: CGFloat, screenHeight: CGFloat) {
        guard keyboardTop(screenHeight: screenHeight) != top else { return }
        UserDefaults.standard.set(Double(top), forKey: topKey)
        UserDefaults.standard.set(Double(screenHeight), forKey: screenKey)
    }
}
