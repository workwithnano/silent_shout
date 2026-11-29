import SwiftUI
import UIKit

/// The paper on the stage: the sign's own picture at `StageLayout.signSize`, placed by one
/// progress value and one turn (`StageLayout.paper`). SwiftUI animates `progress` and
/// `rotationDegrees` together with the stage's spring; everything else is derived from them
/// each frame, so the window, scale, centre and turn always agree.
///
/// What it draws is what the shout draws (`ShoutRenderer`, unchanged): the background
/// aspect-filling the sign, the fit text at `TextFitter.shout`'s size multiplied onto it, and in
/// scroll mode the Core Animation marquee. In scroll mode the card shows the fitted text, as the
/// preview always did, and the marquee takes over during the move (`StageLayout.marqueeWeight`).
/// The marquee view is created when the shout starts and kept until the card has settled back,
/// so a reversal or a half turn never restarts it; transforms on its host do not rebuild it.
struct StagePaper: View, Animatable {
    var progress: CGFloat
    var rotationDegrees: Double
    let layout: StageLayout
    let scene: ShoutScene
    /// The marquee is live: from the start of a shout until the card has settled back.
    let showsMarquee: Bool
    let displayScale: CGFloat
    let cache: ShoutImageCache

    nonisolated var animatableData: AnimatablePair<CGFloat, Double> {
        get { AnimatablePair(progress, rotationDegrees) }
        set {
            progress = newValue.first
            rotationDegrees = newValue.second
        }
    }

    /// The contact shadow under the card: soft, close, no colour.
    static let shadowRadius: CGFloat = 10
    static let shadowOffset: CGFloat = 4
    static let shadowOpacity: Double = 0.45

    var body: some View {
        let paper = layout.paper(progress: progress, rotationDegrees: rotationDegrees)
        let size = layout.signSize
        let window = paper.window
        let scroll = scene.sizing == .scroll
        let weight = scroll ? StageLayout.marqueeWeight(progress: progress) : 0
        ZStack(alignment: .topLeading) {
            if size.width > 0, size.height > 0 {
                Image(uiImage: cache.image(of: Self.fitted(scene), size: size, scale: displayScale, content: .full))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size.width, height: size.height)
                if scroll, showsMarquee {
                    // The same background without the fitted text, over it: as the marquee comes
                    // in, the fitted text goes. At full weight this is exactly the shout.
                    Image(uiImage: cache.image(of: scene, size: size, scale: displayScale, content: .backgroundOnly))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: size.width, height: size.height)
                        .opacity(weight)
                        .transition(.identity)
                    ShoutMarquee(text: scene.text, font: scene.font, size: size, displayScale: displayScale)
                        .frame(width: size.width, height: size.height)
                        .opacity(weight)
                        .transition(.identity)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(WindowShape(window: window))
        .background {
            // The contact shadow, drawn from a plain shape (cheap to shadow) the window's size.
            WindowShape(window: window)
                .fill(Color.black)
                .shadow(color: .black.opacity(Self.shadowOpacity), radius: Self.shadowRadius / max(paper.scale, 0.01), y: Self.shadowOffset / max(paper.scale, 0.01))
        }
        .scaleEffect(paper.scale)
        .rotationEffect(.degrees(paper.rotationDegrees))
        .position(paper.center)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// The card always shows the fitted text, whatever the sizing (the preview never scrolled).
    static func fitted(_ scene: ShoutScene) -> ShoutScene {
        var fitted = scene
        fitted.sizing = .scaleToFit
        return fitted
    }
}

/// A rectangle at a fixed place inside the view, for clipping the sign to the card's window.
private struct WindowShape: Shape {
    let window: CGRect

    func path(in rect: CGRect) -> Path {
        Path(window)
    }
}

/// Keeps the last rendered image of each kind (the fitted picture, and the background alone in
/// scroll mode), so redrawing the stage each frame of a move, or the controls toggling, does not
/// re-render the shout.
@MainActor
final class ShoutImageCache {
    private struct Key: Equatable {
        let scene: ShoutScene
        let size: CGSize
        let scale: CGFloat
    }

    private var entries: [ShoutRenderer.Content: (key: Key, image: UIImage)] = [:]

    func image(of scene: ShoutScene, size: CGSize, scale: CGFloat, content: ShoutRenderer.Content) -> UIImage {
        // The background alone does not depend on the text, font or sizing.
        let keyed = content == .backgroundOnly
            ? ShoutScene(text: "", font: .pencil, sizing: .scaleToFit, background: scene.background)
            : scene
        let key = Key(scene: keyed, size: size, scale: scale)
        if let entry = entries[content], entry.key == key { return entry.image }
        let rendered = ShoutRenderer.image(of: scene, size: size, scale: scale, content: content)
        entries[content] = (key, rendered)
        return rendered
    }
}

/// The scrolling marquee on the sign (`MarqueeView`, on Core Animation). An export draws the
/// same marquee at its start position with `ShoutRenderer.drawMarquee`.
struct ShoutMarquee: UIViewRepresentable {
    let text: String
    let font: ShoutFont
    let size: CGSize
    let displayScale: CGFloat

    func makeUIView(context: Context) -> MarqueeView {
        MarqueeView()
    }

    func updateUIView(_ view: MarqueeView, context: Context) {
        view.configure(text: text, font: font, size: size, displayScale: displayScale)
    }
}
