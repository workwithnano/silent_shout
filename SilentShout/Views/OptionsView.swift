import SwiftUI
import UIKit

/// The Options screen (DESIGN.md, "Options screen"; SPEC.md section 2.1): the three option rows
/// (writing tool, background, presentation) sharing the height above two glass buttons, Help at
/// the bottom leading corner and Next at the bottom trailing corner. The art scales with the
/// screen width (`OptionsLayout`). The Background row's fourth page is the photo print.
///
/// Options sits on the root under the stage. Going to Editing it fades back while the chosen
/// paper lifts out of the Background row and becomes the card (`PaperView` draws the paper
/// meanwhile, from `AppNavigation.rowPaper`, which this view keeps current).
struct OptionsView: View {
    @Environment(ShoutSettings.self) private var settings
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.displayScale) private var displayScale
    /// The longest screen edge in points, for the photo's size limit.
    @State private var screenLength: CGFloat = 0
    /// Where the Background row rests once the user has moved it (nil: where the settings put it).
    private var texturePage: Int? {
        get { navigation.optionsTexturePage }
        nonmutating set { navigation.optionsTexturePage = newValue }
    }

    private var showsHelp: Bool {
        get { navigation.showsHelp }
        nonmutating set { navigation.showsHelp = newValue }
    }

    private var reducesMotion: Bool { navigation.reducesMotion }

    /// The safe-area size Options was last laid out in while it was settled in front. Editing's
    /// keyboard rises while Options is still fading back (and is still up as Options comes
    /// back), so while Options is not settled in front its layout keeps this size whatever the
    /// keyboard does to the space offered: the rows never move, and the paper the hand-off
    /// lifts stays where the row drew it.
    @State private var settledSize: CGSize?

    var body: some View {
        GeometryReader { proxy in
            let size = navigation.isSettledInOptions || settledSize == nil ? proxy.size : settledSize ?? proxy.size
            let layout = OptionsLayout(size: size)
            let origin = proxy.frame(in: .global).origin
            ZStack(alignment: .topLeading) {
                row(.font, layout: layout)
                row(.texture, layout: layout)
                row(.sizing, layout: layout)
                if showsHelp {
                    ForEach(OptionBlock.allCases, id: \.self) { block in
                        callout(block, layout: layout)
                    }
                }
                helpButton.offset(origin: layout.helpButtonFrame.origin)
                nextButton.offset(origin: layout.nextButtonFrame.origin)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .onChange(of: rowPaper(layout: layout, origin: origin), initial: true) { _, paper in
                // Only while settled in front: Options scales a little as it fades back, which
                // moves its frame on screen, but the paper lands where the row rests.
                if navigation.isSettledInOptions || navigation.rowPaper == nil { navigation.rowPaper = paper }
            }
            .onChange(of: proxy.size, initial: true) { _, newSize in
                if navigation.isSettledInOptions { settledSize = newSize }
            }
        }
        .ignoresSafeArea(.keyboard)
        .background {
            GeometryReader { full in
                Color.clear.onAppear { screenLength = max(full.size.width, full.size.height) }
            }
            .ignoresSafeArea()
        }
        // Going to Editing, Options fades back behind the lifted paper.
        .opacity(navigation.screen == .options ? 1 : 0)
        .scaleEffect(navigation.screen == .options || reducesMotion ? 1 : 0.97)
        .allowsHitTesting(navigation.screen == .options)
        .accessibilityHidden(isBehindStage)
        .onChange(of: settings.usesPhoto) { _, uses in
            // The photo came into use elsewhere (never today) or went: keep the row honest.
            if uses { texturePage = BackgroundRow.photoPage }
        }
    }

    // MARK: Rows

    private func row(_ block: OptionBlock, layout: OptionsLayout) -> some View {
        carousel(block, layout: layout)
            .offset(origin: layout.carouselFrame(block).origin)
    }

    /// Editing is in front (or on its way): Options is hidden from VoiceOver.
    private var isBehindStage: Bool { navigation.screen != .options }

    @ViewBuilder
    private func carousel(_ block: OptionBlock, layout: OptionsLayout) -> some View {
        let width = layout.size.width
        let art = layout.artSize
        switch block {
        case .font:
            OptionCarousel(
                title: "Writing tool",
                identifier: OptionsAccessibilityID.carousel(block),
                pageWidth: width,
                pageHeight: art.height,
                count: ShoutFont.allCases.count,
                page: settings.font.rawValue,
                value: settings.font.accessibilityName,
                reducesMotion: reducesMotion,
                dotsIdentifier: OptionsAccessibilityID.dots(block),
                dotsOffset: OptionsLayout.dotsOffset,
                isHidden: isBehindStage,
                onChange: { page in
                    let font = ShoutFont.clamped(page)
                    if settings.font != font { settings.font = font }
                }
            ) { page in
                artImage(ShoutFont.clamped(page).carouselImageName, size: art)
            }
        case .texture:
            let row = backgroundRow
            OptionCarousel(
                title: "Background",
                identifier: OptionsAccessibilityID.carousel(block),
                pageWidth: width,
                pageHeight: art.height,
                count: BackgroundRow.pageCount,
                page: row.page,
                value: backgroundValue(row),
                reducesMotion: reducesMotion,
                dotsIdentifier: OptionsAccessibilityID.dots(block),
                dotsOffset: OptionsLayout.dotsOffset,
                isHidden: isBehindStage,
                onChange: { page in
                    var next = backgroundRow
                    next.show(page: page)
                    apply(next)
                }
            ) { page in
                texturePageView(page, row: row, layout: layout)
                    // The paper on the page the row rests on is the stage's to draw while it is
                    // lifted; it comes back the instant the hand-off has landed (no fade).
                    .opacity(navigation.isPaperLifted && page == row.page ? 0 : 1)
                    .animation(nil, value: navigation.isPaperLifted)
            }
        case .sizing:
            OptionCarousel(
                title: "Presentation",
                identifier: OptionsAccessibilityID.carousel(block),
                pageWidth: width,
                pageHeight: art.height,
                count: ShoutSizing.allCases.count,
                page: settings.sizing.rawValue,
                value: settings.sizing.accessibilityName,
                reducesMotion: reducesMotion,
                dotsIdentifier: OptionsAccessibilityID.dots(block),
                dotsOffset: OptionsLayout.dotsOffset,
                isHidden: isBehindStage,
                onChange: { page in
                    let sizing = ShoutSizing.clamped(page)
                    if settings.sizing != sizing { settings.sizing = sizing }
                }
            ) { page in
                SizingDemoView(
                    sizing: ShoutSizing.clamped(page),
                    artScale: layout.artScale,
                    isAnimating: page == settings.sizing.rawValue && navigation.screen == .options,
                    reducesMotion: reducesMotion
                )
                .frame(width: art.width, height: art.height)
            }
        }
    }

    /// An original photograph scaled to the row's art size.
    private func artImage(_ name: String, size: CGSize) -> some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .frame(width: size.width, height: size.height)
    }

    @ViewBuilder
    private func texturePageView(_ page: Int, row: BackgroundRow, layout: OptionsLayout) -> some View {
        if page < BackgroundRow.photoPage {
            artImage(ShoutTexture.clamped(page).carouselImageName, size: layout.artSize)
        } else {
            PhotoPage(
                art: navigation.printArt.art(
                    photo: settings.photoThumbnail,
                    signSize: CGSize(width: navigation.screenSize.height, height: navigation.screenSize.width),
                    artScale: layout.artScale,
                    displayScale: displayScale
                ),
                hasPhoto: settings.hasStoredPhoto,
                maxPixelLength: PhotoProcessing.maxPixelLength(
                    screenSize: CGSize(width: screenLength, height: screenLength),
                    scale: displayScale
                ),
                onPhoto: choosePhoto,
                onRemove: removePhoto
            )
            .frame(width: layout.artSize.width, height: layout.artSize.height)
        }
    }

    // MARK: The Background row

    private var backgroundRow: BackgroundRow {
        BackgroundRow(
            page: texturePage ?? (settings.usesPhoto ? BackgroundRow.photoPage : settings.texture.rawValue),
            texture: settings.texture,
            usesPhoto: settings.usesPhoto,
            hasPhoto: settings.hasStoredPhoto
        )
    }

    private func backgroundValue(_ row: BackgroundRow) -> String {
        guard row.isOnPhotoPage else { return row.texture.accessibilityName }
        return row.usesPhoto ? PhotoPageValue.photo : PhotoPageValue.none
    }

    /// Writes the row's result to the settings.
    private func apply(_ row: BackgroundRow) {
        texturePage = row.page
        if row.usesPhoto {
            settings.useLastPhoto()
        } else {
            settings.useTexture(row.texture)
        }
    }

    private func choosePhoto(_ image: UIImage) {
        do {
            try settings.usePhoto(image)
        } catch {
            return
        }
        var next = backgroundRow
        next.photoChosen()
        apply(next)
    }

    private func removePhoto() {
        var next = backgroundRow
        next.photoRemoved()
        settings.removePhoto()
        withAnimation(Motion.settle) { apply(next) }
    }

    /// The paper the hand-off lifts, in screen points.
    private func rowPaper(layout: OptionsLayout, origin: CGPoint) -> RowPaper {
        let page = backgroundRow.page
        return RowPaper(
            page: page,
            frame: layout.paperFrame(page: page).offsetBy(dx: origin.x, dy: origin.y),
            artScale: layout.artScale,
            artFrame: layout.artFrame(.texture).offsetBy(dx: origin.x, dy: origin.y)
        )
    }

    // MARK: Help

    private func callout(_ block: OptionBlock, layout: OptionsLayout) -> some View {
        let index = Double(block.rawValue)
        let insertion: AnyTransition = reducesMotion
            ? .opacity.animation(Motion.fade)
            : .scale(scale: 0.6, anchor: .bottomTrailing).combined(with: .opacity)
                .animation(Motion.callout.delay(index * Motion.calloutStagger))
        return HelpCalloutPlaced(block: block, layout: layout)
            .transition(.asymmetric(insertion: insertion, removal: .opacity.animation(Motion.quickFade)))
    }

    // MARK: Buttons

    private var helpButton: some View {
        GlassSymbolButton(symbol: "questionmark", isProminent: showsHelp) {
            withAnimation(Motion.callout) { showsHelp.toggle() }
        }
        .accessibilityLabel("Help")
        .accessibilityAddTraits(showsHelp ? .isSelected : [])
        .accessibilityIdentifier(OptionsAccessibilityID.help)
    }

    private var nextButton: some View {
        GlassSymbolButton(symbol: "arrow.right", isProminent: true) {
            navigation.showEditing()
        }
        .accessibilityLabel("Shout")
        .accessibilityIdentifier(OptionsAccessibilityID.next)
    }
}

/// A help callout placed against its row: its body's frame comes from `OptionsLayout` once its
/// own size is known (Dynamic Type sets it), through alignment guides, so it is in place on its
/// first frame.
private struct HelpCalloutPlaced: View {
    let block: OptionBlock
    let layout: OptionsLayout

    var body: some View {
        HelpCallout(block: block, layout: layout)
            .alignmentGuide(.leading) { d in -layout.calloutBodyFrame(block, bodySize: CGSize(width: d.width, height: d.height)).minX }
            .alignmentGuide(.top) { d in -layout.calloutBodyFrame(block, bodySize: CGSize(width: d.width, height: d.height)).minY }
    }
}

/// The Background carousel's spoken value on the photo page.
enum PhotoPageValue {
    static let photo = "Photo"
    static let none = "No photo"
}

/// Accessibility identifiers the UI tests use (they repeat these strings, since a UI test
/// bundle cannot import the app).
enum OptionsAccessibilityID {
    static let help = "options.help"
    static let next = "options.next"
    static let photo = "options.photo"

    static func carousel(_ block: OptionBlock) -> String {
        "options.carousel.\(block.key)"
    }

    static func dots(_ block: OptionBlock) -> String {
        "options.dots.\(block.key)"
    }

    static func callout(_ block: OptionBlock) -> String {
        "options.help.bubble.\(block.key)"
    }
}

extension OptionBlock {
    /// The UserDefaults key the block's carousel stores.
    var key: String {
        switch self {
        case .font: ShoutSettings.Key.font
        case .texture: ShoutSettings.Key.texture
        case .sizing: ShoutSettings.Key.lettering
        }
    }
}

/// The table behind everything, under the status bar and home indicator too: the original
/// `bkgrnd_main` art with mirrored copies alternating (the 320x461 art was never made to tile; on
/// the original screen one copy covered the 320x460 content area, and plain repetition shows hard
/// seams), built once into the `table` image at the art's own size and centred on the screen.
/// The launch screen shows the same image the same way (Info.plist, `UILaunchScreen`), so the
/// app's first frame takes over from it without the table moving or changing.
struct MainBackground: View {
    var body: some View {
        // An overlay, so the image's own size never takes part in the layout.
        Color.clear
            .overlay { Image(ChromeImage.table.rawValue) }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

private extension View {
    func offset(origin: CGPoint) -> some View {
        offset(x: origin.x, y: origin.y)
    }
}
