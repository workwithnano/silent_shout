import UIKit

/// The photo print on the Background row's fourth page (DESIGN.md, "Options screen"), drawn once
/// into a bitmap that Options shows and the hand-off lifts, so both are the same pixels.
///
/// A print as it lies on the table: a 3:2 picture inside a thin border of the paper's own white,
/// a hair warmer than the photographed cards, with a soft contact shadow cast down and slightly to
/// the right, the way the light falls on the photographed objects beside it (from the upper left).
/// With a photo, the picture is the photo cropped exactly as the Editing card crops it (the
/// shout's canvas, the middle 3:2 of the photo filling the sign), so lifting the print into the
/// card never re-frames it. Without one, the picture area is the unexposed paper, a touch greyer
/// than the border, with one `camera` symbol in the grey of pencil on paper.
@MainActor
enum PrintArt {
    /// The print's picture area and border, in art units (the 200x100 carousel art).
    nonisolated static let pictureUnits = CGSize(width: 120, height: 80)
    nonisolated static let borderUnits: CGFloat = 3.5
    /// Room around the print for its shadow, art units.
    nonisolated static let marginUnits: CGFloat = 6

    static let borderColor = UIColor(red: 0.965, green: 0.957, blue: 0.937, alpha: 1)
    static let blankColor = UIColor(red: 0.925, green: 0.918, blue: 0.898, alpha: 1)
    static let pencilColor = UIColor(red: 0.42, green: 0.42, blue: 0.43, alpha: 1)

    /// The print's outer size, art units.
    nonisolated static var printUnits: CGSize {
        CGSize(width: pictureUnits.width + 2 * borderUnits, height: pictureUnits.height + 2 * borderUnits)
    }

    struct Art {
        let image: UIImage
        /// The picture area inside `image`, image points (what the hand-off moves to the card).
        let picture: CGRect
        /// The whole print (border included) inside `image`, image points.
        let print: CGRect
    }

    /// The print at `artScale` screen points per art unit. `photo` with `signSize` (the sign's
    /// size, for the card's crop); nil draws the blank print.
    static func art(photo: UIImage?, signSize: CGSize, artScale: CGFloat, displayScale: CGFloat) -> Art {
        let unit = max(artScale, 0.01)
        let margin = marginUnits * unit
        let printSize = CGSize(width: printUnits.width * unit, height: printUnits.height * unit)
        let size = CGSize(width: printSize.width + 2 * margin, height: printSize.height + 2 * margin)
        let print = CGRect(x: margin, y: margin, width: printSize.width, height: printSize.height)
        let picture = print.insetBy(dx: borderUnits * unit, dy: borderUnits * unit)
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(displayScale, 1)
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            // The contact shadow: a wide soft one and a close darker one where the print touches.
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0.5 * unit, height: 1.6 * unit), blur: 4 * unit, color: UIColor.black.withAlphaComponent(0.55).cgColor)
            cg.setFillColor(borderColor.cgColor)
            cg.fill(print)
            cg.restoreGState()
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0.1 * unit, height: 0.35 * unit), blur: 0.7 * unit, color: UIColor.black.withAlphaComponent(0.5).cgColor)
            cg.setFillColor(borderColor.cgColor)
            cg.fill(print)
            cg.restoreGState()
            // The picture.
            cg.saveGState()
            cg.clip(to: picture)
            if let photo, photo.size.width > 0, photo.size.height > 0 {
                let crop = cardCrop(photoSize: photo.size, signSize: signSize)
                let factor = picture.width / max(crop.width, 1)
                photo.draw(in: CGRect(
                    x: picture.minX - crop.minX * factor,
                    y: picture.minY - crop.minY * factor,
                    width: photo.size.width * factor,
                    height: photo.size.height * factor
                ))
            } else {
                cg.setFillColor(blankColor.cgColor)
                cg.fill(picture)
                let configuration = UIImage.SymbolConfiguration(pointSize: picture.height * 0.3, weight: .regular)
                if let symbol = UIImage(systemName: "camera", withConfiguration: configuration)?
                    .withTintColor(pencilColor, renderingMode: .alwaysOriginal) {
                    let s = symbol.size
                    symbol.draw(in: CGRect(x: picture.midX - s.width / 2, y: picture.midY - s.height / 2, width: s.width, height: s.height))
                }
            }
            cg.restoreGState()
        }
        return Art(image: image, picture: picture, print: print)
    }

    /// The part of a photo the Editing card shows (photo points): the shout's 3:2 canvas, in the
    /// middle of the sign, with the photo aspect-filling the sign.
    static func cardCrop(photoSize: CGSize, signSize: CGSize) -> CGRect {
        guard signSize.width > 0, signSize.height > 0, photoSize.width > 0, photoSize.height > 0 else {
            return CGRect(origin: .zero, size: photoSize)
        }
        let fill = ShoutCanvas.aspectFillRect(imageSize: photoSize, in: signSize)
        let window = ShoutCanvas(size: signSize).canvasFrame
        let factor = photoSize.width / fill.width
        return CGRect(
            x: (window.minX - fill.minX) * factor,
            y: (window.minY - fill.minY) * factor,
            width: window.width * factor,
            height: window.height * factor
        )
    }
}

/// The last print drawn, so Options and the hand-off share one bitmap and nothing redraws it
/// unless the photo or the size changes.
@MainActor
final class PrintArtCache {
    private struct Key: Equatable {
        let photo: ObjectIdentifier?
        let signSize: CGSize
        let artScale: CGFloat
        let displayScale: CGFloat
    }

    private var last: (key: Key, art: PrintArt.Art)?

    func art(photo: UIImage?, signSize: CGSize, artScale: CGFloat, displayScale: CGFloat) -> PrintArt.Art {
        let key = Key(photo: photo.map(ObjectIdentifier.init), signSize: signSize, artScale: artScale, displayScale: displayScale)
        if let last, last.key == key { return last.art }
        let art = PrintArt.art(photo: photo, signSize: signSize, artScale: artScale, displayScale: displayScale)
        last = (key, art)
        return art
    }
}
