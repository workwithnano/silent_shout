import OSLog
import SwiftUI
import UIKit

/// Why the shout is leaving, for the log (SPEC.md section 1, "Leaving the Shout").
enum ShoutLeaveReason: String, Sendable {
    /// The toolbar's back (one step) button: back to Editing.
    case back
    /// The toolbar's double-back button: back to Options.
    case doubleBack = "double-back"
    /// The phone turned upright (`ShoutLeaveRule`), or uncovered while upright.
    case upright
}

/// The shout's log: a handful of lines per shout (start, presented, leave and why, rotation,
/// dismissal), kept in release builds so a device's log can say where a shout got stuck
/// (issue #4). Never the message, the photo or anything else the user typed or chose.
///
/// Read it from a phone with Console.app, or from the simulator with
/// `xcrun simctl spawn <udid> log show --predicate 'subsystem == "com.corduroying.silentshout" AND category == "shout"'`.
enum ShoutLog {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.corduroying.silentshout", category: "shout")
}

/// What `AppNavigation` asks of whatever puts the shout on screen. `ShoutPresentation` is the
/// real one; unit tests can swap in a recorder.
@MainActor
protocol ShoutPresenting: AnyObject {
    /// Present the shout. Called by `AppNavigation.startShout` once it has accepted the start.
    func presentShout(orientation: UIInterfaceOrientation)
    /// Take the shout away (rotate to portrait, then dissolve). Called by
    /// `AppNavigation.endShout`, every exit.
    func leaveShout(reason: ShoutLeaveReason)
}

/// Presents and dismisses the shout imperatively, as `AppNavigation` starts and ends it, the way
/// the original did: a full-screen modal with a cross-dissolve (`UIModalTransitionStyleCrossDissolve`)
/// over whatever is on screen, and the same dissolve away.
///
/// It holds the presented `ShoutHostingController` itself. Nothing here waits for SwiftUI to
/// re-render a view: the root view that used to drive this through a representable's update is
/// covered by the full-screen shout, and leaving must not depend on SwiftUI updating a view
/// that is off screen (issue #4). `ShoutAnchor` in the root view only tells this object which
/// window to present in.
///
/// SwiftUI's `fullScreenCover` only slides up, which is why this goes through UIKit. Being a
/// separate view controller also gives the shout its own landscape orientations while Editing
/// underneath stays portrait.
@MainActor
final class ShoutPresentation: ShoutPresenting {
    /// The root view's anchor controller; the shout is presented from the top of its window's
    /// presentation chain.
    weak var anchor: UIViewController?
    /// Builds the shout's SwiftUI content (`RootView` sets it, with the environment).
    var content: (() -> AnyView)?
    /// True as the shout is presented, false once its dismissal has completed.
    var onScreenChange: ((Bool) -> Void)?
    /// Called when the presentation's animation has completed.
    var onPresented: (() -> Void)?
    /// Called if there was nowhere to present the shout, so `AppNavigation` can stop shouting.
    var onPresentFailed: (() -> Void)?

    /// The shout on screen or on its way there; nil once it has started leaving.
    private(set) var shout: ShoutHostingController?

    func presentShout(orientation: UIInterfaceOrientation) {
        guard shout == nil, let content else { return }
        let shout = ShoutHostingController(rootView: content(), orientation: orientation)
        self.shout = shout
        // Present after the current SwiftUI update (the Done key or the rotation's onChange),
        // from the topmost controller. A leave requested before this runs cancels it.
        Task { @MainActor [weak self] in
            guard let self, self.shout === shout else { return }
            var top = self.anchor?.view.window?.rootViewController
            while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
            guard let top else {
                ShoutLog.logger.error("shout: nowhere to present from")
                self.shout = nil
                self.onPresentFailed?()
                return
            }
            self.onScreenChange?(true)
            // Landscape only from here on (PLAN ruling 2). Set quietly, in the same turn as the
            // presentation, so the presentation does the rotating and Editing does not turn first.
            OrientationLock.setQuietly(.landscape)
            let onPresented = self.onPresented
            top.present(shout, animated: true) {
                ShoutLog.logger.log("shout: presented")
                onPresented?()
            }
        }
    }

    func leaveShout(reason: ShoutLeaveReason) {
        ShoutLog.logger.log("shout: leave requested (\(reason.rawValue, privacy: .public))")
        guard let shout else {
            ShoutLog.logger.log("shout: nothing presented to leave")
            return
        }
        self.shout = nil
        let onScreenChange = onScreenChange
        shout.leave {
            onScreenChange?(false)
        }
    }
}

/// An invisible controller in the root view's background. It is only an anchor: it gives
/// `ShoutPresentation` the window to present in. Presenting and leaving do not go through its
/// updates.
struct ShoutAnchor: UIViewControllerRepresentable {
    let presentation: ShoutPresentation

    func makeUIViewController(context: Context) -> UIViewController {
        let anchor = UIViewController()
        anchor.view.isUserInteractionEnabled = false
        presentation.anchor = anchor
        return anchor
    }

    func updateUIViewController(_ anchor: UIViewController, context: Context) {
        presentation.anchor = anchor
    }
}

/// When a leaving shout dissolves away (SPEC.md section 1): normally once the rotation to
/// portrait has finished, so Editing reappears upright. This is a safety net in product code,
/// not a test timeout: if no rotation has begun within `rotationStartLimit` of asking for it,
/// or one that began has not finished within `rotationFinishLimit` of asking, or the system
/// refuses it, the shout dissolves anyway, then the app is portrait (issue #4: a shout that
/// waits for a rotation that never comes can never be left).
///
/// The normal rotation takes about 0.3 to 0.4 s. Both limits are short and fixed.
struct ShoutLeaveSequence: Equatable, Sendable {
    /// No rotation has begun this long after asking for portrait: dismiss.
    static let rotationStartLimit: Duration = .milliseconds(500)
    /// A rotation that began has not finished this long after asking: dismiss.
    static let rotationFinishLimit: Duration = .milliseconds(1000)

    enum Outcome: String, Equatable, Sendable {
        /// The rotation finished (or the interface was already portrait).
        case rotated
        /// No rotation began, or it did not finish, in time.
        case timedOut = "timed out"
        /// The system refused the geometry update.
        case refused
    }

    private(set) var hasRotationBegun = false
    /// Set once: the shout dismisses exactly once.
    private(set) var outcome: Outcome?

    /// A size transition began while leaving (the rotation to portrait).
    mutating func rotationBegan() {
        guard outcome == nil else { return }
        hasRotationBegun = true
    }

    /// The rotation's transition completed. Returns true when the shout should dismiss now.
    mutating func rotationFinished() -> Bool {
        finish(.rotated)
    }

    /// The system refused the geometry update. Returns true when the shout should dismiss now.
    mutating func refused() -> Bool {
        finish(.refused)
    }

    /// `rotationStartLimit` has passed. Returns true (dismiss now) unless a rotation is under way.
    mutating func startLimitPassed() -> Bool {
        hasRotationBegun ? false : finish(.timedOut)
    }

    /// `rotationFinishLimit` has passed. Returns true unless the shout has already dismissed.
    mutating func finishLimitPassed() -> Bool {
        finish(.timedOut)
    }

    private mutating func finish(_ result: Outcome) -> Bool {
        guard outcome == nil else { return false }
        outcome = result
        return true
    }
}

/// The shout's view controller: full screen, cross-dissolve, status bar hidden (SPEC.md
/// section 2.3), landscape only, home indicator auto-hidden, screen kept awake.
///
/// Orientation: it reports `OrientationLock.mask` as its supported orientations, so the
/// window's mask and its own always agree. The presenter sets the mask to landscape as it
/// presents; the presentation rotates to `orientation` (upright for the landscape the phone
/// is held in, or landscape right from the Done key) and the system then follows the phone
/// between the two landscapes. `leave(completion:)` sets the mask back to portrait, waits for
/// that rotation (bounded by `ShoutLeaveSequence`), and then dissolves away, so Editing
/// reappears upright in portrait.
final class ShoutHostingController: UIHostingController<AnyView> {
    private let presentationOrientation: UIInterfaceOrientation
    private(set) var hasAppeared = false
    private(set) var isLeaving = false
    private var pendingLeave: (() -> Void)?
    private var sequence = ShoutLeaveSequence()
    private var onDismissed: (() -> Void)?
    private var idleTimerWasDisabled = false

    init(rootView: AnyView, orientation: UIInterfaceOrientation) {
        presentationOrientation = orientation
        super.init(rootView: rootView)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { OrientationLock.mask }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { presentationOrientation }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // A sign that sleeps is not much of a sign (QUESTIONS.md). Restored on the way out.
        idleTimerWasDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        if let pendingLeave {
            self.pendingLeave = nil
            pendingLeave()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = idleTimerWasDisabled
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        guard isLeaving else { return }
        #if DEBUG
        if UITestHooks.ignoresShoutRotation { return }
        #endif
        sequence.rotationBegan()
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self, self.sequence.rotationFinished() else { return }
            self.dismissShout()
        }
    }

    /// Every way out of the shout (back, double-back, turning upright) ends here: portrait for
    /// the rest of the app, then the cross-dissolve away. `completion` runs once the dismissal
    /// has finished. A leave requested while the shout is still dissolving in waits for it to
    /// finish appearing, since UIKit ignores a dismissal during a presentation.
    func leave(completion: @escaping () -> Void) {
        guard presentingViewController != nil else {
            // Never presented (the leave came first): nothing to dismiss.
            OrientationLock.set(.portrait)
            ShoutLog.logger.log("shout: dismissed (never presented)")
            completion()
            return
        }
        guard hasAppeared else {
            pendingLeave = { [weak self] in self?.leave(completion: completion) }
            return
        }
        guard !isLeaving else { return }
        isLeaving = true
        onDismissed = completion
        OrientationLock.set(.portrait)
        guard !isPortrait, let scene = view.window?.windowScene else {
            ShoutLog.logger.log("shout: already portrait")
            _ = sequence.rotationFinished()
            dismissShout(logsRotation: false)
            return
        }
        ShoutLog.logger.log("shout: rotation to portrait requested")
        // Normally the mask change above has already started the rotation; this makes sure of
        // it. Its handler runs only if the system refuses.
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.sequence.refused() else { return }
                self.dismissShout()
            }
        }
        // The safety net (`ShoutLeaveSequence`): dismiss anyway if the rotation does not come.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: ShoutLeaveSequence.rotationStartLimit)
            guard let self, self.sequence.startLimitPassed() else { return }
            self.dismissShout()
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: ShoutLeaveSequence.rotationFinishLimit)
            guard let self, self.sequence.finishLimitPassed() else { return }
            self.dismissShout()
        }
    }

    private var isPortrait: Bool {
        view.window?.windowScene?.effectiveGeometry.interfaceOrientation.isPortrait ?? true
    }

    /// The dissolve away, once per shout (`ShoutLeaveSequence` decides when).
    private func dismissShout(logsRotation: Bool = true) {
        let outcome = sequence.outcome?.rawValue ?? "rotated"
        if sequence.outcome == .rotated {
            if logsRotation { ShoutLog.logger.log("shout: rotation completed") }
        } else {
            ShoutLog.logger.error("shout: rotation \(outcome, privacy: .public); dismissing anyway")
        }
        let completion = onDismissed
        onDismissed = nil
        guard let presenter = presentingViewController else {
            OrientationLock.set(.portrait)
            completion?()
            return
        }
        let rotated = sequence.outcome == .rotated
        presenter.dismiss(animated: true) {
            // Already portrait on the normal path. After a timeout or refusal the shout went
            // first, so turn the app upright now that the landscape-only shout has gone.
            if !rotated { OrientationLock.enforce(.portrait) }
            ShoutLog.logger.log("shout: dismissed")
            completion?()
        }
    }
}
