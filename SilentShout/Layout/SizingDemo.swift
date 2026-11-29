import CoreGraphics
import Foundation

/// The Presentation row's two demonstrations as pure functions of time (DESIGN.md, "Sizing
/// demos"), replacing the original's two 40-frame bitmap loops with the same thing drawn live.
/// Everything is in the original art's 200x100 units; the view scales it.
///
/// Measured from the original frames (`scale_000NN`, `Scroll-Your-Note_000NN`, @2x): four white
/// corner brackets around a 95x62.5 box centred a little left of the art's middle, 12.5 long
/// and 1.5 thick, with a soft dark shadow down and to the right; light condensed capitals;
/// 5 s per loop.
enum SizingDemo {
    /// One loop, as the original's 40 frames at 8 fps.
    static let loopDuration: Double = ShoutSizing.animationDuration
    static let originalFrameInterval: Double = 0.125

    /// The bracketed box, in art units.
    static let box = CGRect(x: 51.5, y: 19, width: 95, height: 62.5)
    static let bracketLength: CGFloat = 12.5
    static let bracketThickness: CGFloat = 1.5

    /// Time within the loop, 0..<loopDuration.
    static func loopTime(_ elapsed: Double) -> Double {
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        return elapsed.truncatingRemainder(dividingBy: loopDuration)
    }

    // MARK: Scale your note

    static let scaleWords = "SCALE YOUR NOTE"
    /// Letters typed by each of the original's 40 frames: typed by hand, unevenly, finished by
    /// frame 20 (2.5 s), then held.
    static let scaleLettersByFrame: [Int] = [0, 1, 2, 3, 4, 4, 5, 5, 5, 6, 7, 7, 8, 9, 9, 10, 10, 11, 12, 12]
        + Array(repeating: 13, count: 20)
    /// The text's largest size (a lone letter does not fill the box), art units.
    static let scaleMaxFontSize: CGFloat = 34
    /// Where the words fit: the box less a small margin.
    static var scaleTextBox: CGRect { box.insetBy(dx: box.width * 0.08, dy: box.height * 0.07) }
    /// Capitals' height and the distance between lines, per point of font size.
    static let capHeightRatio: CGFloat = 0.7
    static let linePitchRatio: CGFloat = 0.86
    /// A re-fit after a letter eases over this long rather than jumping.
    static let refitDuration: Double = 0.1

    static func scaleFrame(at time: Double) -> Int {
        min(Int(loopTime(time) / originalFrameInterval), scaleLettersByFrame.count - 1)
    }

    /// The lines showing after `letters` letters: one word per line, as the original broke them.
    static func scaleLines(letters: Int) -> [String] {
        var remaining = max(letters, 0)
        var lines: [String] = []
        for word in scaleWords.split(separator: " ") {
            guard remaining > 0 else { break }
            lines.append(String(word.prefix(remaining)))
            remaining -= min(word.count, remaining)
        }
        return lines
    }

    /// The font size that fits `lines` in the box: no line wider than it, the stack of lines no
    /// taller, and never above the largest size. `width` measures a line at size 1.
    static func scaleFontSize(lines: [String], width: (String) -> CGFloat) -> CGFloat {
        guard !lines.isEmpty else { return scaleMaxFontSize }
        let textBox = scaleTextBox
        let widest = lines.map(width).max() ?? 0
        let byWidth = widest > 0 ? textBox.width / widest : scaleMaxFontSize
        let unitHeight = capHeightRatio + CGFloat(lines.count - 1) * linePitchRatio
        let byHeight = textBox.height / unitHeight
        return min(scaleMaxFontSize, byWidth, byHeight)
    }

    /// The lines and size to draw at `time`: the size eases from the previous frame's fit to
    /// this frame's over `refitDuration`.
    static func scaleState(at time: Double, width: (String) -> CGFloat) -> (lines: [String], fontSize: CGFloat) {
        let frame = scaleFrame(at: time)
        let lines = scaleLines(letters: scaleLettersByFrame[frame])
        let current = scaleFontSize(lines: lines, width: width)
        guard frame > 0 else { return (lines, current) }
        let previous = scaleFontSize(lines: scaleLines(letters: scaleLettersByFrame[frame - 1]), width: width)
        let into = loopTime(time) - Double(frame) * originalFrameInterval
        let progress = smoothstep(min(max(into / refitDuration, 0), 1))
        return (lines, previous + (current - previous) * CGFloat(progress))
    }

    /// The still shown with Reduce Motion: the words typed and fitted.
    static let scaleStillTime: Double = loopDuration - 0.01
    /// A moment in the hold after the last letter (and its re-fit), which shows the same as the still.
    static let scaleHoldStart: Double = 2.75

    // MARK: Scroll your note

    static let scrollWords = "SCROLL YOUR NOTE"
    static let scrollFontSize: CGFloat = 26
    /// Space between the end of the words and their next pass, as a share of the box's width.
    static let scrollGapRatio: CGFloat = 0.61
    /// Where the next pass starts at time 0, as a share of the box's width (the original's first
    /// frame shows the end of one pass at the left and the start of the next at the right).
    static let scrollStartRatio: CGFloat = 0.8

    /// One pass: the words plus the gap.
    static func scrollPeriod(textWidth: CGFloat) -> CGFloat {
        textWidth + box.width * scrollGapRatio
    }

    /// The x of the pass that starts inside the box at time 0, at `time` (it moves left at a
    /// constant speed, one period per loop). Draw copies one period either side.
    static func scrollX(at time: Double, textWidth: CGFloat) -> CGFloat {
        let period = scrollPeriod(textWidth: textWidth)
        return box.minX + box.width * scrollStartRatio - CGFloat(loopTime(time) / loopDuration) * period
    }

    /// The still shown with Reduce Motion: the words starting at the box's left edge.
    static func scrollStillTime(textWidth: CGFloat) -> Double {
        let period = scrollPeriod(textWidth: textWidth)
        guard period > 0 else { return 0 }
        return Double(box.width * scrollStartRatio / period) * loopDuration
    }

    static func smoothstep(_ t: Double) -> Double {
        t * t * (3 - 2 * t)
    }
}
