import SwiftUI
import UIKit

/// One Presentation option's demonstration, drawn live at display rate and sharp at any size
/// (DESIGN.md, "Sizing demos"): the words typed into four corner brackets and re-fitted to them
/// as they grow ("Scale your note"), or the words scrolling through the brackets ("Scroll your
/// note"). The timing and proportions are the original loops' (`SizingDemo`). Only a visible,
/// running page animates; with Reduce Motion it shows one still, representative frame.
struct SizingDemoView: View {
    let sizing: ShoutSizing
    /// Screen points per art point.
    let artScale: CGFloat
    /// The page is the one showing and the screen is up: animate. Otherwise a still.
    let isAnimating: Bool
    let reducesMotion: Bool

    @State private var start = Date.now
    /// Where the loop stopped (the page swiped away, or Options fading back behind the paper):
    /// it holds that frame, and carries on from it, so stopping and starting never jump.
    @State private var heldTime: Double?

    /// A geometric system face close to the original's thin capitals (Avenir ships with iOS);
    /// the system font if it were ever missing.
    static func font(size: CGFloat) -> UIFont {
        UIFont(name: "Avenir-Light", size: size) ?? .systemFont(ofSize: size, weight: .light)
    }

    /// A line's width at font size 1 (measured at 100, where rounding cannot matter).
    static func unitWidth(_ line: String) -> CGFloat {
        (line as NSString).size(withAttributes: [.font: font(size: 100)]).width / 100
    }

    var body: some View {
        // One view either way (a paused timeline shows the still), so starting and stopping
        // never swaps one drawing for another.
        TimelineView(.animation(minimumInterval: nil, paused: !moves)) { context in
            canvas(time: moves ? context.date.timeIntervalSince(start) : (heldTime ?? stillTime))
        }
        .onChange(of: moves, initial: true) { old, moving in
            if moving {
                // Start from what the page shows, so it does not jump as it comes to life.
                start = Date.now.addingTimeInterval(-(heldTime ?? startTime))
                heldTime = nil
            } else if old, !reducesMotion {
                heldTime = Date.now.timeIntervalSince(start)
            }
        }
    }

    private var moves: Bool { isAnimating && !reducesMotion }

    /// Where a loop picks up when the page starts moving: the scrolling words from where the
    /// still has them; the scaled words in their hold, typed and fitted, as the still shows them.
    private var startTime: Double {
        switch sizing {
        case .scaleToFit: SizingDemo.scaleHoldStart
        case .scroll: stillTime
        }
    }

    private var stillTime: Double {
        switch sizing {
        case .scaleToFit: SizingDemo.scaleStillTime
        case .scroll: SizingDemo.scrollStillTime(textWidth: Self.unitWidth(SizingDemo.scrollWords) * SizingDemo.scrollFontSize)
        }
    }

    private func canvas(time: Double) -> some View {
        Canvas { context, _ in
            context.scaleBy(x: artScale, y: artScale)
            // The original's soft dark shadow, down and to the right, under everything white.
            context.addFilter(.shadow(color: .black.opacity(0.55), radius: 1.2 * artScale, x: 0.8, y: 1.2))
            drawBrackets(in: &context)
            switch sizing {
            case .scaleToFit: drawScale(in: &context, time: time)
            case .scroll: drawScroll(in: &context, time: time)
            }
        }
        .accessibilityHidden(true)
    }

    private func drawBrackets(in context: inout GraphicsContext) {
        let box = SizingDemo.box
        let length = SizingDemo.bracketLength
        var path = Path()
        // Each corner: an L of two strokes meeting at the corner.
        for (corner, dx, dy) in [
            (CGPoint(x: box.minX, y: box.minY), 1.0, 1.0),
            (CGPoint(x: box.maxX, y: box.minY), -1.0, 1.0),
            (CGPoint(x: box.minX, y: box.maxY), 1.0, -1.0),
            (CGPoint(x: box.maxX, y: box.maxY), -1.0, -1.0),
        ] {
            path.move(to: CGPoint(x: corner.x + dx * length, y: corner.y))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * length))
        }
        context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: SizingDemo.bracketThickness, lineCap: .butt, lineJoin: .miter))
    }

    private func drawScale(in context: inout GraphicsContext, time: Double) {
        let state = SizingDemo.scaleState(at: time, width: Self.unitWidth)
        guard !state.lines.isEmpty else { return }
        let size = state.fontSize
        let pitch = size * SizingDemo.linePitchRatio
        let capHeight = size * SizingDemo.capHeightRatio
        let blockHeight = capHeight + CGFloat(state.lines.count - 1) * pitch
        let box = SizingDemo.scaleTextBox
        let font = Font(Self.font(size: size))
        let uiFont = Self.font(size: size)
        // Lines are placed by their baselines, so capitals stack evenly about the box's middle.
        var baseline = box.midY - blockHeight / 2 + capHeight
        for line in state.lines {
            let text = context.resolve(Text(line).font(font).foregroundStyle(.white))
            let measured = text.measure(in: CGSize(width: 1000, height: 1000))
            // `measure` includes the font's ascent above the capitals; draw from the top.
            let top = baseline - uiFont.ascender
            context.draw(text, in: CGRect(x: box.midX - measured.width / 2, y: top, width: measured.width, height: measured.height))
            baseline += pitch
        }
    }

    private func drawScroll(in context: inout GraphicsContext, time: Double) {
        let size = SizingDemo.scrollFontSize
        let uiFont = Self.font(size: size)
        let text = context.resolve(Text(SizingDemo.scrollWords).font(Font(uiFont)).foregroundStyle(.white))
        let measured = text.measure(in: CGSize(width: 2000, height: 1000))
        let period = SizingDemo.scrollPeriod(textWidth: measured.width)
        let box = SizingDemo.box
        let capHeight = uiFont.capHeight
        let top = box.midY + capHeight / 2 - uiFont.ascender
        var clipped = context
        // The words show only between the brackets, as in the original.
        clipped.clip(to: Path(CGRect(x: box.minX, y: box.minY - 10, width: box.width, height: box.height + 20)))
        let x = SizingDemo.scrollX(at: time, textWidth: measured.width)
        for k in -1...1 {
            let originX = x + CGFloat(k) * period
            guard originX < box.maxX, originX + measured.width > box.minX else { continue }
            clipped.draw(text, in: CGRect(x: originX, y: top, width: measured.width, height: measured.height))
        }
    }
}
