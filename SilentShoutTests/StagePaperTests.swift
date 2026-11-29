import SwiftUI
import Testing
import UIKit
@testable import SilentShout

/// The paper on the stage (`PaperView`) draws the shout's own picture (`ShoutRenderer`,
/// unchanged): the full-screen sign, turned either way, is pixel for pixel the shout at the same
/// size, and the Editing card is the middle of that same picture.
@Suite("Stage paper", .serialized)
@MainActor
struct StagePaperTests {
    /// iPhone 17 Pro, portrait, 3x.
    static let screen = CGSize(width: 402, height: 874)
    static let scale: CGFloat = 3
    static let layout = StageLayout(screen: screen, safeArea: StageInsets(top: 62, left: 0, bottom: 34, right: 0), barTop: 486)

    private func scene(_ text: String, sizing: ShoutSizing = .scaleToFit, font: ShoutFont = .pencil, texture: ShoutTexture = .notecard) -> ShoutScene {
        ShoutScene(text: text, font: font, sizing: sizing, background: .texture(texture))
    }

    @Test func thePicturesAreTheRenderersPictures() throws {
        let pictures = PaperPictures()
        let size = Self.layout.signSize
        let fit = scene("Hi Mom!")
        let full = try #require(pictures.picture(for: fit, size: size, scale: 2, liveScale: nil))
        #expect(try bytes(full.image) == bytes(ShoutRenderer.image(of: fit, size: size, scale: 2)))
        #expect(full.frame == CGRect(origin: .zero, size: size))
        #expect(pictures.isReady(fit, size: size, scale: 2))
        // Asked again: the same picture, not a new render.
        #expect(pictures.picture(for: fit, size: size, scale: 2, liveScale: nil)?.image === full.image)
        // Scroll mode: the paper shows the background alone (the marquee draws the line), and
        // that does not depend on the message.
        let scroll = scene("Can you pick up milk on the way home?", sizing: .scroll)
        let background = try #require(pictures.picture(for: scroll, size: size, scale: 2, liveScale: nil))
        #expect(try bytes(background.image) == bytes(ShoutRenderer.image(of: scroll, size: size, scale: 2, content: .backgroundOnly)))
        let other = ShoutScene(text: "Other", font: .keyboard, sizing: .scroll, background: scroll.background)
        #expect(pictures.picture(for: other, size: size, scale: 2, liveScale: nil)?.image === background.image)
    }

    /// While the card rests in Editing a new message is drawn at the card's resolution at once;
    /// the full-size picture replaces it once prepared, and is the same picture.
    @Test func typingDrawsAtTheCardsResolutionFirst() async throws {
        let pictures = PaperPictures()
        let size = Self.layout.signSize
        let typed = scene("Over here")
        let live = try #require(pictures.picture(for: typed, size: size, scale: 3, liveScale: 2))
        #expect(live.image.scale == 2)
        #expect(live.frame == CGRect(origin: .zero, size: size))
        #expect(!pictures.isReady(typed, size: size, scale: 3))
        pictures.prepare(typed, size: size, scale: 3, after: .zero)
        let revision = pictures.revision
        for _ in 0..<50 where pictures.revision == revision { await Task.yield() }
        #expect(pictures.isReady(typed, size: size, scale: 3))
        let full = try #require(pictures.picture(for: typed, size: size, scale: 3, liveScale: 2))
        #expect(full.image.scale == 3)
        // The stand-in is the same picture at a lower resolution.
        let downscaled = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 2; f.opaque = true; return f }()).image { _ in
            full.image.draw(in: CGRect(origin: .zero, size: size))
        }
        let result = try compare(live.image, downscaled)
        #expect(result.mean < 2, "mean difference \(result.mean)")
    }

    /// The full-screen sign on screen, turned back upright, against the shout's picture at the
    /// same size: the stage changes where the paper is, never what it shows.
    @Test(arguments: SignSide.allCases)
    func theSignIsTheShoutsPicture(side: SignSide) throws {
        for shout in [scene("Hi Mom!"), scene("Can you pick up milk, eggs and bread on the way home?", font: .dryErase, texture: .cardboard)] {
            let host = try Host(shout, targets: PaperTargets(progress: 1, rotationDegrees: side.rotationDegrees, handoff: 1))
            defer { host.close() }
            let onScreen = upright(host.snapshot(), side: side)
            let expected = ShoutRenderer.image(of: shout, size: Self.layout.signSize, scale: Self.scale)
            let result = try compare(onScreen, expected)
            #expect(result.mean < 1, "\(side): mean difference \(result.mean)")
            #expect(result.off <= result.count / 1000, "\(side): \(result.off) of \(result.count) pixels differ by more than 40")
        }
    }

    /// The card in Editing is the sign's middle (the 3:2 canvas, where the fitted text is),
    /// scaled down: the same picture, so the move between them has nothing to swap.
    @Test func theCardIsTheMiddleOfTheSign() throws {
        let shout = scene("Gate B12", font: .keyboard, texture: .whiteboard)
        let host = try Host(shout, targets: PaperTargets(progress: 0, rotationDegrees: 0, handoff: 1))
        defer { host.close() }
        let card = Self.layout.cardFrame
        let snapshot = host.snapshot()
        let onCard = try crop(snapshot, to: card)
        // The renderer's picture, cut to the canvas and drawn at the card's size.
        let sign = ShoutRenderer.image(of: shout, size: Self.layout.signSize, scale: Self.scale)
        let window = Self.layout.cardWindow
        let format = UIGraphicsImageRendererFormat()
        format.scale = Self.scale
        format.opaque = true
        let expected = UIGraphicsImageRenderer(size: card.size, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            let factor = card.width / window.width
            sign.draw(in: CGRect(x: -window.minX * factor, y: -window.minY * factor,
                                 width: Self.layout.signSize.width * factor, height: Self.layout.signSize.height * factor))
        }
        let result = try compare(onCard, expected)
        // Downscaling filters differ a little between Core Animation and Core Graphics.
        #expect(result.mean < 4, "mean difference \(result.mean)")
        #expect(result.off <= result.count / 100, "\(result.off) of \(result.count) pixels differ by more than 40")
    }

    // MARK: Helpers

    @MainActor
    private final class Host {
        let window: UIWindow
        let paper = PaperView()

        init(_ shout: ShoutScene, targets: PaperTargets) throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: StagePaperTests.screen)
            let controller = UIViewController()
            controller.view.backgroundColor = .white
            paper.frame = CGRect(origin: .zero, size: StagePaperTests.screen)
            controller.view.addSubview(paper)
            window.rootViewController = controller
            window.isHidden = false
            let picture = PaperPictures().picture(for: shout, size: StagePaperTests.layout.signSize, scale: StagePaperTests.scale, liveScale: nil)
            paper.update(layout: StagePaperTests.layout, targets: targets, animated: false, lift: nil, liftImage: nil,
                         picture: picture, marquee: nil, displayScale: StagePaperTests.scale)
            controller.view.layoutIfNeeded()
        }

        func snapshot() -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = StagePaperTests.scale
            format.opaque = true
            return UIGraphicsImageRenderer(size: StagePaperTests.screen, format: format).image { _ in
                _ = window.drawHierarchy(in: CGRect(origin: .zero, size: StagePaperTests.screen), afterScreenUpdates: true)
            }
        }

        func close() { window.isHidden = true }
    }

    /// Turns a portrait snapshot of the sign on `side` back to the sign's own upright picture.
    private func upright(_ image: UIImage, side: SignSide) -> UIImage {
        let size = Self.layout.signSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = Self.scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            // Undo the sign's turn.
            cg.rotate(by: -CGFloat(side.rotationDegrees) * .pi / 180)
            image.draw(in: CGRect(x: -Self.screen.width / 2, y: -Self.screen.height / 2, width: Self.screen.width, height: Self.screen.height))
        }
    }

    private func crop(_ image: UIImage, to rect: CGRect) throws -> UIImage {
        let cgImage = try #require(image.cgImage)
        let pixels = CGRect(x: rect.minX * Self.scale, y: rect.minY * Self.scale, width: rect.width * Self.scale, height: rect.height * Self.scale).integral
        let cropped = try #require(cgImage.cropping(to: pixels))
        return UIImage(cgImage: cropped, scale: Self.scale, orientation: .up)
    }

    private struct Comparison {
        let off: Int
        let count: Int
        let mean: Double
    }

    /// Compares two pictures pixel by pixel over the smaller of the two sizes.
    private func compare(_ a: UIImage, _ b: UIImage) throws -> Comparison {
        let ca = try #require(a.cgImage), cb = try #require(b.cgImage)
        let width = min(ca.width, cb.width), height = min(ca.height, cb.height)
        let pa = try bytes(ca, width: width, height: height), pb = try bytes(cb, width: width, height: height)
        var off = 0, total = 0
        for i in stride(from: 0, to: pa.count, by: 4) {
            let d = max(abs(Int(pa[i]) - Int(pb[i])), abs(Int(pa[i + 1]) - Int(pb[i + 1])), abs(Int(pa[i + 2]) - Int(pb[i + 2])))
            total += d
            if d > 40 { off += 1 }
        }
        let count = width * height
        return Comparison(off: off, count: count, mean: Double(total) / Double(max(count, 1)))
    }

    private func bytes(_ image: UIImage) throws -> [UInt8] {
        let cgImage = try #require(image.cgImage)
        return try bytes(cgImage, width: cgImage.width, height: cgImage.height)
    }

    /// The top-left `width` x `height` pixels, RGBA.
    private func bytes(_ cgImage: CGImage, width: Int, height: Int) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ))
            // Core Graphics is y up: draw so the image's top-left lands at the buffer's start.
            context.draw(cgImage, in: CGRect(x: 0, y: height - cgImage.height, width: cgImage.width, height: cgImage.height))
        }
        return bytes
    }
}
