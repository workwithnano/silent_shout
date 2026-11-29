import CoreGraphics
import UIKit

/// The original's fit-to-box rule (SPEC.md sections 6.1 and 6.2) for the shout (the Editing
/// card is the shout's own picture, so there is one fit).
///
/// Start at `maxSize`, step down by `step`, and stop at the first size whose word-wrapped
/// height in a box `boxWidth` wide is at most `boxHeight`. If no size fits, the result is
/// `minSize`, the last size tried. (The original loops `for (i = max; i > 10; i -= 2)` and
/// sets the font at the top of each pass, so a text that never fits keeps the size of the
/// last pass, 12, not the loop's exit value of 10.)
///
/// The numbers are points in the original reference box. Callers draw the result scaled
/// uniformly with that box (PLAN.md ruling 5).
struct TextFitter: Equatable, Sendable {
    let boxWidth: CGFloat
    let boxHeight: CGFloat
    let maxSize: CGFloat
    let minSize: CGFloat
    let step: CGFloat

    /// The shout in fit mode: a 420 pt wide box, fits at 280 pt or less, 360 pt down to 12 pt.
    static let shout = TextFitter(boxWidth: 420, boxHeight: 280, maxSize: 360, minSize: 12, step: 2)

    /// Every size the rule tries, largest first: `maxSize`, `maxSize - step`, ..., `minSize`.
    var candidateSizes: [CGFloat] {
        guard step > 0, maxSize >= minSize else { return [minSize] }
        return Array(stride(from: maxSize, through: minSize, by: -step))
    }

    /// The rule itself, with the measuring left to the caller: `heightAt(size)` is the
    /// word-wrapped height of the text at that font size in a `boxWidth` wide box.
    func fontSize(heightAt: (CGFloat) -> CGFloat) -> CGFloat {
        for size in candidateSizes where heightAt(size) <= boxHeight {
            return size
        }
        return minSize
    }

    /// The font size for `text` in the font named `fontName` (the system font if that name
    /// is not registered). Empty text gets `maxSize`: there is nothing to fit or draw.
    ///
    /// The rule above, found by halving instead of stepping: a word-wrapped text's height never
    /// shrinks as its font grows, so the sizes that fit are exactly those below some point, and
    /// a binary search finds the first of them in about 8 measurements instead of up to 175
    /// (a long message took tens of milliseconds per keystroke). `TextFitterTests` checks it
    /// against the step-by-step search over a broad corpus in all three fonts.
    func fontSize(for text: String, fontName: String) -> CGFloat {
        guard !text.isEmpty else { return maxSize }
        let sizes = candidateSizes
        func fits(_ index: Int) -> Bool {
            let size = sizes[index]
            let font = UIFont(name: fontName, size: size) ?? .systemFont(ofSize: size)
            return Self.wrappedHeight(of: text, font: font, width: boxWidth) <= boxHeight
        }
        // The first (largest) size that fits; none: the last size tried.
        var low = 0, high = sizes.count
        while low < high {
            let middle = (low + high) / 2
            if fits(middle) { high = middle } else { low = middle + 1 }
        }
        return low < sizes.count ? sizes[low] : minSize
    }

    /// The modern form of the original's
    /// `sizeWithFont:constrainedToSize:CGSizeMake(width, MAXFLOAT) lineBreakMode:UILineBreakModeWordWrap`:
    /// the height of the text word-wrapped to `width` (a word wider than the box breaks
    /// between characters, as UILabel does), rounded up to whole points.
    static func wrappedHeight(of text: String, font: UIFont, width: CGFloat) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let rect = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: [.font: font, .paragraphStyle: paragraph],
            context: nil
        )
        return rect.height.rounded(.up)
    }
}
