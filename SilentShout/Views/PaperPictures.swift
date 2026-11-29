import Observation
import SwiftUI
import UIKit

/// The pictures the paper shows, rendered ahead of the moments they are needed (`PaperView`
/// draws them; `ShoutRenderer` makes them, unchanged).
///
/// The card is the sign's own picture at the sign's full size (2622x1206 pixels on an iPhone 17
/// Pro), so starting a shout or the hand-off is a pure move of one picture. Rendering it takes
/// tens of milliseconds, which must never happen on the frame a move starts, nor on every
/// keystroke:
///
/// - **While the card rests in Editing**, a change of message is drawn at once at the card's own
///   resolution (the same picture, about a third of the pixels), and the full-size picture
///   follows once typing pauses (`prepare`).
/// - **Anywhere else** (a move, Options), the full-size picture is what is shown. It is kept
///   current from Options too (a change of writing tool or paper prepares it on the next turn of
///   the run loop), so a tap on Next finds it ready. Only if it is still missing at the moment a
///   move starts is it rendered there and then: never stale.
///
/// In scroll mode the paper shows the background alone and the marquee draws the line.
@Observable
@MainActor
final class PaperPictures {
    /// Bumped when a prepared picture lands, so the stage takes it.
    private(set) var revision = 0

    struct Key: Equatable {
        let scene: ShoutScene
        let size: CGSize
        let scale: CGFloat
    }

    @ObservationIgnored private var full: (key: Key, picture: PaperPicture)?
    @ObservationIgnored private var live: (key: Key, picture: PaperPicture)?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var pendingKey: Key?

    /// How long typing must pause before the full-size picture is rendered.
    static let typingPause: Duration = .milliseconds(250)

    /// What the paper draws for `scene`: the fitted text on the background, or in scroll mode
    /// the background alone.
    static func content(_ scene: ShoutScene) -> ShoutScene {
        switch scene.sizing {
        case .scaleToFit: scene
        case .scroll: ShoutScene(text: "", font: .pencil, sizing: .scaleToFit, background: scene.background)
        }
    }

    static func key(_ scene: ShoutScene, size: CGSize, scale: CGFloat) -> Key {
        Key(scene: content(scene), size: size, scale: scale)
    }

    /// The picture to show now. `liveScale` (the card's pixels per sign point) allows a quick
    /// stand-in at that resolution while the full-size picture is not ready; nil requires the
    /// full-size picture.
    func picture(for scene: ShoutScene, size: CGSize, scale: CGFloat, liveScale: CGFloat?) -> PaperPicture? {
        guard size.width > 0, size.height > 0, scale > 0 else { return nil }
        let key = Self.key(scene, size: size, scale: scale)
        if let full, full.key == key { return full.picture }
        if let liveScale, liveScale > 0, liveScale < scale {
            if let live, live.key == key { return live.picture }
            let picture = Self.render(key, scale: liveScale)
            live = (key, picture)
            return picture
        }
        return renderFull(key)
    }

    /// Renders the full-size picture for `scene` after `delay` (replacing an earlier request),
    /// unless it is already there.
    func prepare(_ scene: ShoutScene, size: CGSize, scale: CGFloat, after delay: Duration) {
        guard size.width > 0, size.height > 0, scale > 0 else { return }
        let key = Self.key(scene, size: size, scale: scale)
        guard full?.key != key else { return }
        pending?.cancel()
        pendingKey = key
        pending = Task { @MainActor [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            } else {
                await Task.yield()
            }
            guard let self, !Task.isCancelled, self.pendingKey == key else { return }
            self.pendingKey = nil
            if self.full?.key != key {
                _ = self.renderFull(key)
                self.revision += 1
            }
        }
    }

    /// Whether the full-size picture for `scene` is ready.
    func isReady(_ scene: ShoutScene, size: CGSize, scale: CGFloat) -> Bool {
        full?.key == Self.key(scene, size: size, scale: scale)
    }

    private func renderFull(_ key: Key) -> PaperPicture {
        let picture = Self.render(key, scale: key.scale)
        full = (key, picture)
        return picture
    }

    private static func render(_ key: Key, scale: CGFloat) -> PaperPicture {
        let image = ShoutRenderer.image(of: key.scene, size: key.size, scale: scale)
        return PaperPicture(image: image, frame: CGRect(origin: .zero, size: key.size))
    }
}
