import PhotosUI
import SwiftUI
import UIKit

/// The print as a control: tapping it opens a system menu anchored to it with "Take Photo"
/// (when the device has a camera), "Choose Photo" and, when a photo is stored, "Remove Photo".
/// A chosen or taken photo is drawn upright, downscaled to the screen's longest edge in pixels
/// and handed to `onPhoto` (`PhotoProcessing`, unchanged from the faithful rewrite).
struct PhotoPage: View {
    /// The print as drawn (`PrintArt`), shared with the hand-off.
    let art: PrintArt.Art
    let hasPhoto: Bool
    /// The photo's size limit in pixels.
    let maxPixelLength: CGFloat
    let onPhoto: (UIImage) -> Void
    let onRemove: () -> Void

    @State private var showsLibrary = false
    @State private var showsCamera = false
    @State private var libraryItem: PhotosPickerItem?

    var body: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo", systemImage: "camera") { showsCamera = true }
            }
            Button("Choose Photo", systemImage: "photo.on.rectangle") { chooseFromLibrary() }
            if hasPhoto {
                Button("Remove Photo", systemImage: "trash", role: .destructive, action: onRemove)
            }
        } label: {
            Image(uiImage: art.image)
                .frame(width: art.image.size.width, height: art.image.size.height)
                .contentShape(Rectangle().path(in: art.print))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Background Photo")
        .accessibilityValue(hasPhoto ? "Photo" : "No photo")
        .accessibilityIdentifier(OptionsAccessibilityID.photo)
        .photosPicker(isPresented: $showsLibrary, selection: $libraryItem, matching: .images, preferredItemEncoding: .current)
        .onChange(of: libraryItem) { _, item in
            guard let item else { return }
            libraryItem = nil
            Task { @MainActor in
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                use(image)
            }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraPicker { image in
                showsCamera = false
                if let image { use(image) }
            }
            .ignoresSafeArea()
        }
    }

    private func chooseFromLibrary() {
        #if DEBUG
        if UITestHooks.usesPhotoFixture {
            use(PhotoFixture.make())
            return
        }
        #endif
        showsLibrary = true
    }

    private func use(_ image: UIImage) {
        onPhoto(PhotoProcessing.prepared(image, maxPixelLength: maxPixelLength))
    }
}

/// The system camera (`UIImagePickerController`, `NSCameraUsageDescription`). Reports the
/// photo taken, or nil when cancelled.
struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void

        init(onFinish: @escaping (UIImage?) -> Void) {
            self.onFinish = onFinish
        }

        nonisolated func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let image = info[.originalImage] as? UIImage
            MainActor.assumeIsolated { onFinish(image) }
        }

        nonisolated func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            MainActor.assumeIsolated { onFinish(nil) }
        }
    }
}
