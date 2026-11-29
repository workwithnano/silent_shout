import MessageUI
import UIKit

/// Presents something that sends the shout as a message, and reports when it has gone. The app
/// uses `MessageComposer`; UI tests swap in a stand-in (`UITestHooks.messages`), since the
/// simulator cannot send messages.
@MainActor
protocol MessageComposing: AnyObject {
    /// Presents with the picture attached. Returns false, presenting nothing, if there is
    /// nowhere to present from. `onFinish` runs once it has been dismissed (sent or cancelled).
    @discardableResult
    func present(imageData: Data, onFinish: @escaping @MainActor () -> Void) -> Bool
}

/// The Messages composer with the shout attached (`Silent Shout.png`), presented over Editing in
/// portrait: the stage settles the sign back into the card first (DESIGN.md, "Send in iMessage").
@MainActor
final class MessageComposer: NSObject, MessageComposing, MFMessageComposeViewControllerDelegate,
    UIAdaptivePresentationControllerDelegate {
    private var onFinish: (@MainActor () -> Void)?

    @discardableResult
    func present(imageData: Data, onFinish: @escaping @MainActor () -> Void) -> Bool {
        guard let top = UIApplication.shared.topViewController else { return false }
        let composer = MFMessageComposeViewController()
        composer.messageComposeDelegate = self
        composer.addAttachmentData(imageData, typeIdentifier: ShoutExport.imageTypeIdentifier, filename: ShoutExport.attachmentFileName)
        self.onFinish = onFinish
        top.present(composer, animated: true)
        // A swipe down that closes the sheet without the composer's own Cancel still ends it.
        composer.presentationController?.delegate = self
        return true
    }

    private func finish() {
        let onFinish = onFinish
        self.onFinish = nil
        onFinish?()
    }

    nonisolated func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        MainActor.assumeIsolated { finish() }
    }

    nonisolated func messageComposeViewController(
        _ controller: MFMessageComposeViewController,
        didFinishWith result: MessageComposeResult
    ) {
        MainActor.assumeIsolated {
            controller.dismiss(animated: true) { [weak self] in
                self?.finish()
            }
        }
    }
}

extension UIApplication {
    /// The view controller at the top of the foreground window's presentation chain.
    var topViewController: UIViewController? {
        let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}
