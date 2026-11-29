import SwiftUI

/// Accessibility identifiers the UI tests use (repeated there as strings).
enum ShoutAccessibilityID {
    static let text = "shout.text"
    static let back = "shout.back"
    static let doubleBack = "shout.doubleBack"
    static let share = "shout.share"
    static let saveToCameraRoll = "shout.saveToCameraRoll"
    static let sendInMessages = "shout.sendInMessages"
    static let savedNote = "shout.saved"
}

/// The shout's controls, drawn in sign coordinates inside the turned sign so they are upright
/// for the person holding the phone (DESIGN.md, "The stage"): a floating group of glass buttons
/// along the sign's top edge, inside the real safe area as mapped onto the sign. Double-back and
/// back at the leading end; export at the trailing end, which expands in place into "Save to
/// Camera Roll" and "Send in iMessage" (the latter only when the device can send).
struct SignControls: View {
    /// The band the controls sit in (sign coordinates, `StageLayout.controlBand`).
    let band: CGRect
    let signSize: CGSize
    let isExportExpanded: Bool
    let actions: [ExportAction]
    let onDoubleBack: () -> Void
    let onBack: () -> Void
    let onExport: () -> Void
    let onAction: (ExportAction) -> Void

    @Namespace private var glass

    var body: some View {
        ZStack(alignment: .topLeading) {
            // The two ways back share one glass capsule, as a system toolbar groups its items.
            HStack(spacing: 0) {
                SymbolButton(symbol: "chevron.left.2", action: onDoubleBack)
                    .accessibilityLabel("Back 2 Steps")
                    .accessibilityHint("Returns to the options.")
                    .accessibilityIdentifier(ShoutAccessibilityID.doubleBack)
                SymbolButton(symbol: "chevron.left", action: onBack)
                    .accessibilityLabel("Back 1 Step")
                    .accessibilityHint("Returns to editing your message.")
                    .accessibilityIdentifier(ShoutAccessibilityID.back)
            }
            .padding(.horizontal, 2)
            .glassEffect(.regular.interactive(), in: .capsule)
            .frame(width: band.width, height: band.height, alignment: .leading)
            .offset(x: band.minX, y: band.minY)

            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 10) {
                    if isExportExpanded {
                        ForEach(actions, id: \.self) { action in
                            GlassLabelButton(title: action.title) { onAction(action) }
                                .glassEffectID(action.title, in: glass)
                                .accessibilityIdentifier(Self.identifier(for: action))
                        }
                    } else {
                        GlassSymbolButton(symbol: "square.and.arrow.up", action: onExport)
                            .glassEffectID("export", in: glass)
                            .accessibilityLabel("Export Shout")
                            .accessibilityHint("Saves the shout to your photos or sends it in a message.")
                            .accessibilityIdentifier(ShoutAccessibilityID.share)
                    }
                }
            }
            .frame(width: band.width, height: band.height, alignment: .trailing)
            .offset(x: band.minX, y: band.minY)
        }
        .frame(width: signSize.width, height: signSize.height, alignment: .topLeading)
    }

    static func identifier(for action: ExportAction) -> String {
        switch action {
        case .saveToCameraRoll: ShoutAccessibilityID.saveToCameraRoll
        case .sendInMessages: ShoutAccessibilityID.sendInMessages
        }
    }
}

/// One SF Symbol in a 44 pt target, no background of its own (it sits in a shared glass capsule).
struct SymbolButton: View {
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: GlassSymbolButton.size, height: GlassSymbolButton.size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A round glass button holding one SF Symbol, 44 pt (DESIGN.md: system glass, system symbols,
/// at least 44 pt targets). `isProminent` draws it as the system draws a prominent glass button
/// (filled glass in the tint, here white, with a dark glyph); a toggle shows its on state that
/// way too, as toolbar toggles do.
struct GlassSymbolButton: View {
    static let size: CGFloat = 44

    let symbol: String
    var isProminent = false
    let action: () -> Void

    var body: some View {
        // Prominent glass is the system's glass tinted with the tint colour (what
        // `.glassProminent` draws); applied directly so the button keeps its exact 44 pt.
        Button(action: action) { label }
            .buttonStyle(.plain)
            .glassEffect(isProminent ? .regular.tint(.white).interactive() : .regular.interactive(), in: .circle)
    }

    private var label: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(isProminent ? AnyShapeStyle(Color.black) : AnyShapeStyle(.primary))
            .frame(width: Self.size, height: Self.size)
            .contentShape(Circle())
    }
}

/// A labelled glass capsule, the height of `GlassSymbolButton`.
struct GlassLabelButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(minHeight: GlassSymbolButton.size)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// The brief confirmation after Save to Camera Roll, near the sign's bottom edge; it fades away
/// after a couple of seconds. VoiceOver announces the same words.
struct SavedNote: View {
    static let text = "Saved to Photos"

    var body: some View {
        Text(Self.text)
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 18)
            .frame(minHeight: GlassSymbolButton.size)
            .glassEffect(.regular, in: .capsule)
            .accessibilityIdentifier(ShoutAccessibilityID.savedNote)
    }
}
