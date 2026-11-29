import PhotosUI
import SwiftUI
import UIKit

/// The photo print: the Background row's fourth page (DESIGN.md, "Options screen"). With a
/// photo stored it is that photo as a paper print (aspect-filled inside a thin white border);
/// with none, a blank print with one `camera` symbol in the grey of pencil on paper. A soft
/// contact shadow grounds it on the table as the photographed papers' own shadows ground them.
/// The hand-off to Editing draws the same view, so the print it lifts is this print.
struct PhotoPrint: View {
    let image: UIImage?
    let size: CGSize
    /// Screen points per art point (the border and shadow scale with the art).
    let artScale: CGFloat

    /// A print's white: a touch warmer than pure white, as the photographed cards are.
    static let paper = Color(red: 0.97, green: 0.965, blue: 0.95)
    /// Pencil graphite on paper.
    static let pencil = Color(red: 0.42, green: 0.42, blue: 0.43)

    var body: some View {
        let border = OptionsLayout.printBorderUnits * artScale
        ZStack {
            Rectangle().fill(Self.paper)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: max(size.width - 2 * border, 0), height: max(size.height - 2 * border, 0))
                    .clipped()
            } else {
                Image(systemName: "camera")
                    .font(.system(size: size.height * 0.26, weight: .regular))
                    .foregroundStyle(Self.pencil)
            }
        }
        .frame(width: size.width, height: size.height)
        .compositingGroup()
        .shadow(color: .black.opacity(0.42), radius: 2.5 * artScale, y: 1.5 * artScale)
    }
}

/// The print as a control: tapping it opens a system menu anchored to it with "Take Photo"
/// (when the device has a camera), "Choose Photo" and, when a photo is stored, "Remove Photo".
/// A chosen or taken photo is drawn upright, downscaled to the screen's longest edge in pixels
/// and handed to `onPhoto` (`PhotoProcessing`, unchanged from the faithful rewrite).
struct PhotoPage: View {
    let image: UIImage?
    let hasPhoto: Bool
    let printSize: CGSize
    let artScale: CGFloat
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
            PhotoPrint(image: image, size: printSize, artScale: artScale)
                .contentShape(Rectangle())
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
