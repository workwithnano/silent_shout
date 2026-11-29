import SwiftUI

/// One help label on Options (DESIGN.md, "Help"; SPEC.md section 8): the original bubble's
/// words in white system type on its red, with a small pointer from the body's lower right down
/// to the row's object, drawn in code. It never takes touches; VoiceOver reads it while help
/// shows.
struct HelpCallout: View {
    let block: OptionBlock
    /// Places the body and the pointer's tip (`calloutBodyFrame`, `calloutTip`).
    let layout: OptionsLayout

    /// The original bubbles' red, sampled from `help_bubble-*.png` (the body's commonest pixels
    /// lie between #942C2C and #A03030).
    static let red = Color(red: 154 / 255, green: 44 / 255, blue: 44 / 255)
    static let cornerRadius: CGFloat = 6

    var body: some View {
        Text(Self.label(block))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                GeometryReader { proxy in
                    let body = layout.calloutBodyFrame(block, bodySize: proxy.size)
                    let tip = layout.calloutTip(block)
                    CalloutShape(bodySize: proxy.size, tip: CGPoint(x: tip.x - body.minX, y: tip.y - body.minY), cornerRadius: Self.cornerRadius)
                        .fill(Self.red)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.label(block))
            .accessibilityIdentifier(OptionsAccessibilityID.callout(block))
            .allowsHitTesting(false)
    }

    /// The words on the original bubbles.
    static func label(_ block: OptionBlock) -> String {
        switch block {
        case .font: "Writing Tool"
        case .texture: "Background"
        case .sizing: "Presentation"
        }
    }
}

/// A rounded body with a pointer: the pointer's base sits on the body's bottom edge, just left
/// of `tip.x`, and its point is at `tip` (below the body).
struct CalloutShape: Shape {
    let bodySize: CGSize
    let tip: CGPoint
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: CGRect(origin: .zero, size: bodySize), cornerRadius: cornerRadius, style: .continuous)
        let width = OptionsLayout.calloutPointerWidth
        let baseRight = min(tip.x + 2, bodySize.width - cornerRadius)
        let baseLeft = max(baseRight - width, cornerRadius)
        path.move(to: CGPoint(x: baseLeft, y: bodySize.height - 0.5))
        path.addLine(to: tip)
        path.addLine(to: CGPoint(x: baseRight, y: bodySize.height - 0.5))
        path.closeSubpath()
        return path
    }
}
