#if DEBUG
import SwiftUI
import UIKit

/// The launch arguments the UI tests pass, and what they switch on. All of it is compiled into
/// debug builds only, and each hook does nothing unless its argument is on the command line, so
/// a normal launch (or any release build) behaves as if this file did not exist.
///
/// The UI tests repeat these strings, since a UI test bundle cannot import the app.
enum UITestHooks {
    /// Clear the stored settings and photo before the model is created, so a test starts from
    /// the original defaults.
    static let resetSettings = "-UITestResetSettings"
    /// `-UITestPhotoSaver saved|denied|failed`: save to a fake photo library that answers at
    /// once, instead of the real permission prompt and the shared simulator's library.
    static let photoSaver = "-UITestPhotoSaver"
    /// "Choose Photo" uses `PhotoFixture` instead of opening the system photo picker.
    static let photoFixture = "-UITestPhotoFixture"
    /// The stage carries `ShoutStateProbe`, so a test can wait on the app's own state (an
    /// orientation received, the sign shown, the card settled back) instead of on time.
    static let shoutState = "-UITestShoutState"
    /// "Send in iMessage" is offered and presents `FakeMessageComposer` instead of Messages,
    /// which the simulator cannot send with.
    static let messages = "-UITestMessages"
    /// The stage behaves as with Reduce Motion on (the cross-fade instead of the move), which a
    /// UI test cannot switch in the simulator's settings.
    static let reduceMotion = "-UITestReduceMotion"

    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static var resetsSettings: Bool { arguments.contains(resetSettings) }
    static var usesPhotoFixture: Bool { arguments.contains(photoFixture) }
    static var showsShoutState: Bool { arguments.contains(shoutState) }
    static var usesFakeMessages: Bool { arguments.contains(messages) }
    static var reducesMotion: Bool { arguments.contains(reduceMotion) }

    /// The fake photo library asked for, if any.
    static var fakePhotoSaver: FakePhotoLibrarySaver? {
        guard let index = arguments.firstIndex(of: photoSaver), index + 1 < arguments.count else { return nil }
        switch arguments[index + 1] {
        case "saved": return FakePhotoLibrarySaver(result: .saved)
        case "denied": return FakePhotoLibrarySaver(result: .denied)
        case "failed": return FakePhotoLibrarySaver(result: .failed)
        default: return nil
        }
    }
}

/// The UI tests' stand-in for the photo library: answers at once, touches nothing on the device.
struct FakePhotoLibrarySaver: PhotoLibrarySaving {
    let result: PhotoSaveResult

    func save(_ imageData: Data) async -> PhotoSaveResult { result }
}

/// A photo the app draws for UI tests, so they never drive the system picker: a blue-to-violet
/// gradient with lighter rings, 2000x3000 pixels stored with orientation `.right`, so it shows
/// as a 3000x2000 landscape picture and exercises the orientation fix like a real camera photo.
/// Every pixel is clearly blue, which the UI tests sample to tell it from the paper textures.
enum PhotoFixture {
    static func make() -> UIImage {
        let size = CGSize(width: 2000, height: 3000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let colors = [
                UIColor(red: 0.10, green: 0.22, blue: 0.80, alpha: 1).cgColor,
                UIColor(red: 0.42, green: 0.16, blue: 0.86, alpha: 1).cgColor,
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            cg.setLineWidth(60)
            for (index, radius) in stride(from: 250.0, through: 1450.0, by: 300.0).enumerated() {
                let alpha = index.isMultiple(of: 2) ? 0.35 : 0.2
                cg.setStrokeColor(UIColor(red: 0.6, green: 0.7, blue: 1, alpha: alpha).cgColor)
                cg.strokeEllipse(in: CGRect(x: size.width * 0.3 - radius, y: size.height * 0.6 - radius, width: radius * 2, height: radius * 2))
            }
        }
        guard let cgImage = drawn.cgImage else { return drawn }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .right)
    }
}

/// The UI tests' stand-in for `DeviceMessageAvailability`: the device can send.
struct FakeMessageAvailability: MessageAvailability {
    var canSendImage: Bool { true }
}

/// The UI tests' stand-in for the Messages composer: a plain portrait screen presented the same
/// way, over Editing, that reports what it was given (`debug.fakeComposer`, value
/// "Silent Shout.png <width>x<height>" in pixels) and has a Cancel button
/// (`debug.fakeComposer.cancel`) that dismisses it as the composer's Cancel does.
@MainActor
final class FakeMessageComposer: MessageComposing {
    @discardableResult
    func present(imageData: Data, onFinish: @escaping @MainActor () -> Void) -> Bool {
        guard let top = UIApplication.shared.topViewController else { return false }
        let controller = UIViewController()
        controller.isModalInPresentation = true
        controller.view.backgroundColor = .systemBackground
        let label = UILabel()
        label.text = "Fake composer"
        label.accessibilityIdentifier = "debug.fakeComposer"
        if let image = UIImage(data: imageData), let cgImage = image.cgImage {
            label.accessibilityValue = "\(ShoutExport.attachmentFileName) \(cgImage.width)x\(cgImage.height)"
        }
        let cancel = UIButton(type: .system, primaryAction: UIAction(title: "Cancel") { [weak controller] _ in
            controller?.dismiss(animated: true) { onFinish() }
        })
        cancel.accessibilityIdentifier = "debug.fakeComposer.cancel"
        let stack = UIStackView(arrangedSubviews: [label, cancel])
        stack.axis = .vertical
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: controller.view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor),
        ])
        top.present(controller, animated: true)
        return true
    }
}

/// Invisible elements on the root that report the app's state, so UI tests wait on the app
/// rather than on time:
///
/// - `debug.shoutState`: the device orientation the app last received and where the paper is:
///   "shouting", "leaving" (the sign settling back), "editing" (the card settled in Editing, the
///   hand-off finished) or "options" (Options, or the hand-off between the two), for example
///   "landscapeLeft shouting" or "portrait editing".
/// - `debug.shoutPresented`: "presented" once the sign is up and still (the move or half turn
///   has finished), "presenting" while it moves, "none" otherwise.
/// - `debug.shoutSide`: the side the sign faces (`landscapeLeft`, `landscapeRight`) or "none".
/// - `debug.screen`: "options" or "editing" once the hand-off has settled there, "toOptions" or
///   "toEditing" while it moves.
struct ShoutStateProbe: View {
    static let identifier = "debug.shoutState"
    static let presentedIdentifier = "debug.shoutPresented"
    static let sideIdentifier = "debug.shoutSide"
    static let screenIdentifier = "debug.screen"

    let navigation: AppNavigation

    private var stage: ShoutStage { navigation.stage }

    var body: some View {
        HStack(spacing: 0) {
            element("Shout state", Self.identifier, "\(ShoutOrientationRule.name(of: navigation.deviceOrientation)) \(status)")
            element("Shout presentation", Self.presentedIdentifier, stage.isShouting ? (stage.isMoving ? "presenting" : "presented") : "none")
            element("Shout side", Self.sideIdentifier, stage.side?.rawValue ?? "none")
            element("Screen", Self.screenIdentifier, screen)
        }
        .allowsHitTesting(false)
    }

    private var status: String {
        if stage.isShouting { return "shouting" }
        if stage.isMoving { return "leaving" }
        return navigation.isSettledInEditingScreen ? "editing" : "options"
    }

    private var screen: String {
        switch (navigation.screen, navigation.isHandoffMoving) {
        case (.options, false): "options"
        case (.editing, false): "editing"
        case (.options, true): "toOptions"
        case (.editing, true): "toEditing"
        }
    }

    private func element(_ label: String, _ identifier: String, _ value: String) -> some View {
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
            .accessibilityValue(value)
    }
}
#endif
