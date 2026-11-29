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
///
/// **The hand-off from Options** (`handoff` below 1, with `row` set): the card's frame runs on a
/// straight line from the paper in the Background row to the Editing card
/// (`StageLayout.handoffCardFrame`), and two pictures of the same paper share that one moving
/// frame: the row's photograph (the stack or board, or the print) and the card (the sign's own
/// rendering). The card comes in over the photograph, then the photograph's edges go
/// (`StageLayout.handoffCardOpacity`, `handoffStackOpacity`). At `handoff` 0 this draws exactly
/// what the row draws, and at 1 exactly the Editing card, so handing over to either is invisible.
struct StagePaper: View, Animatable {
    var progress: CGFloat
    var rotationDegrees: Double
    /// 0: the paper in the Background row; 1: the Editing card (and on into the shout).
    var handoff: CGFloat = 1
    let layout: StageLayout
    let scene: ShoutScene
    /// The marquee is live: from the start of a shout until the card has settled back.
    let showsMarquee: Bool
    let displayScale: CGFloat
    let cache: ShoutImageCache
    /// The paper in the Background row and its photograph, for the hand-off; nil draws the card
    /// alone (Reduce Motion cross-fades instead).
    var row: RowPaper? = nil
    var rowPicture: RowPicture? = nil
    /// Draws nothing (Options is settled in front). A plain property, not animated: the paper
    /// appears and goes in the same frame as the row's photograph goes and comes back.
    var isHidden = false

    nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, Double>, CGFloat> {
        get { AnimatablePair(AnimatablePair(progress, rotationDegrees), handoff) }
        set {
            progress = newValue.first.first
            rotationDegrees = newValue.first.second
            handoff = newValue.second
        }
    }

    /// The contact shadow under the card: soft, close, no colour.
    static let shadowRadius: CGFloat = 10
    static let shadowOffset: CGFloat = 4
    static let shadowOpacity: Double = 0.45

    var body: some View {
        if isHidden {
            Color.clear
                .accessibilityHidden(true)
                .allowsHitTesting(false)
                .transition(.identity)
        } else {
            content
                .transition(.identity)
        }
    }

    @ViewBuilder
    private var content: some View {
        let lifting = row != nil && rowPicture != nil && handoff < 1
        let card = lifting ? layout.handoffCardFrame(handoff, from: row?.frame ?? .zero) : layout.cardFrame
        ZStack(alignment: .topLeading) {
            if lifting, let rowPicture {
                let stackOpacity = StageLayout.handoffStackOpacity(handoff)
                if stackOpacity > 0 {
                    // The row's picture shares the paper's frame and turn (double-back runs the
                    // leave and the hand-off together, so the paper can still be turning).
                    let paper = layout.paper(progress: progress, rotationDegrees: rotationDegrees, card: card)
                    let size = CGSize(width: paper.window.width * paper.scale, height: paper.window.height * paper.scale)
                    RowPictureView(picture: rowPicture, frame: CGRect(origin: .zero, size: size))
                        .frame(width: size.width, height: size.height)
                        .rotationEffect(.degrees(paper.rotationDegrees))
                        .position(paper.center)
                        .opacity(stackOpacity)
                }
            }
            sign(card: card)
                .opacity(lifting ? StageLayout.handoffCardOpacity(handoff) : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// The sign's picture, as the card at `card` or on its way to the full-screen sign.
    @ViewBuilder
    private func sign(card: CGRect) -> some View {
        let paper = layout.paper(progress: progress, rotationDegrees: rotationDegrees, card: card)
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
    }

    /// The card always shows the fitted text, whatever the sizing (the preview never scrolled).
    static func fitted(_ scene: ShoutScene) -> ShoutScene {
        var fitted = scene
        fitted.sizing = .scaleToFit
        return fitted
    }
}

/// What the Background row shows for the paper the hand-off lifts.
enum RowPicture {
    /// One of the original photographs (the art is 200x100 points; `paperUnits` is the paper
    /// in it, `ShoutTexture.carouselPaperRect`).
    case photograph(name: String, paperUnits: CGRect)
    /// The photo print (`PhotoPrint`), with the photo or blank.
    case print(UIImage?)
}

/// The row's picture of the paper drawn so its paper fills `frame` (the photograph
/// aspect-filling it by its paper, which at the row's own frame is exactly the row's drawing).
struct RowPictureView: View {
    let picture: RowPicture
    let frame: CGRect

    var body: some View {
        switch picture {
        case .photograph(let name, let paper):
            let scale = max(frame.width / max(paper.width, 1), frame.height / max(paper.height, 1))
            let art = OptionsLayout.artUnits
            Image(name)
                .resizable()
                .interpolation(.high)
                .frame(width: art.width * scale, height: art.height * scale)
                .position(x: frame.midX + (art.width / 2 - paper.midX) * scale,
                          y: frame.midY + (art.height / 2 - paper.midY) * scale)
        case .print(let image):
            PhotoPrint(image: image, size: frame.size, artScale: frame.width / OptionsLayout.printUnits.width)
                .position(x: frame.midX, y: frame.midY)
        }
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
