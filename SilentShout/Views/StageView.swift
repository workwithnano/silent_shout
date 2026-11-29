import SwiftUI
import UIKit

/// Accessibility identifiers the UI tests use (repeated there as strings).
enum EditingAccessibilityID {
    static let back = "editing.back"
    static let textField = "editing.textField"
    static let preview = "editing.preview"
}

/// The stage: Editing and the shout as one place (DESIGN.md, "The stage" and "Editing chrome";
/// SPEC.md sections 2.2, 2.3, 7 and 9). The interface is always portrait.
///
/// - **Editing**: the paper as a card in the upper part of the screen with the message fitted
///   on it live, and the text bar (a glass back button and the field in a glass capsule) on the
///   keyboard.
/// - **The shout**: the same paper turned a quarter turn and grown to cover the screen, with
///   its controls drawn inside the turned sign.
///
/// `AppNavigation.stage` says which (`ShoutStage`); `StageLayout` turns that into geometry;
/// `PaperView` draws the paper and moves it on Core Animation.
///
/// The stage is always on the root, above Options, and takes part only while
/// `AppNavigation.screen` is Editing (otherwise it draws nothing and is hidden from touches and
/// VoiceOver). Going to Editing, `PaperView` lifts the paper from the Background row
/// (`AppNavigation.rowPaper`) into the card while the text bar and keyboard arrive; going back,
/// the card lands in its row.
///
/// The field's text lives in `draft` and is written to `ShoutSettings.text` on every change of
/// state (PLAN ruling 9): back to Options, the shout starting (Done or turning), and the app
/// leaving the foreground. It is reloaded from the settings when the shout leaves.
struct StageView: View {
    @Environment(ShoutSettings.self) private var settings
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale

    @State private var draft = ""
    /// Set by the way back to Options, just before the hand-off: the bar fades at once, on its
    /// own short curve (see `backToOptions`).
    @State private var isBarDismissed = false
    @State private var pictures = PaperPictures()
    /// When the marquee started (the shout's start), shared by every view of the sign; nil holds
    /// it at its start position, as the Editing card shows it.
    @State private var marqueeStart: CFTimeInterval?

    // Geometry, measured in the window's coordinates.
    /// The whole screen (the window): never the keyboard's business.
    private var screenFrame: CGRect { CGRect(origin: .zero, size: navigation.screenSize) }
    /// The container safe area (never the keyboard).
    @State private var safeFrame: CGRect = .zero
    /// The safe area's top as it was in Editing (the status bar hides on the shout, which on a
    /// phone without a Dynamic Island changes the inset; the card must not move for it).
    @State private var editingSafeTop: CGFloat?
    @State private var barFrame: CGRect = .zero
    /// The text bar's top while the keyboard was last up: the card stays centred above it while
    /// the keyboard goes down and comes back, so it never moves with the keyboard.
    @State private var keyboardBarTop: CGFloat?

    // The shout's chrome.
    @State private var controlsShown = false
    @State private var isExportExpanded = false
    @State private var isSaving = false
    @State private var saveProblem: PhotoSaveResult?
    @State private var showsSavedNote = false
    @State private var composer: any MessageComposing = ShoutExport.makeMessageComposer()
    private let exportActions = ExportAction.available(messages: ShoutExport.messageAvailability)

    /// Space between the text bar and the keyboard (or the home indicator).
    static let barBottomGap: CGFloat = 8
    static let barSideMargin: CGFloat = 16

    private var stage: ShoutStage { navigation.stage }

    /// Reduce Motion, or the UI tests' stand-in for it (set on the root).
    private var reducesMotion: Bool { navigation.reducesMotion }

    /// The stage is in front: Editing, the hand-off to it, or the shout.
    private var isActive: Bool { navigation.screen == .editing }

    /// Something of the stage shows: in front, or the card on its way back to its row.
    private var isPaperShown: Bool { isActive || navigation.isHandoffMoving || stage.isShouting }

    private var scene: ShoutScene {
        ShoutScene(text: draft, font: settings.font, sizing: settings.sizing, background: settings.background)
    }

    private var safeInsets: StageInsets {
        guard screenFrame.width > 0, safeFrame.width > 0 else { return StageInsets() }
        return StageInsets(
            top: max(safeFrame.minY - screenFrame.minY, 0),
            left: max(safeFrame.minX - screenFrame.minX, 0),
            bottom: max(screenFrame.maxY - safeFrame.maxY, 0),
            right: max(screenFrame.maxX - safeFrame.maxX, 0)
        )
    }

    private var layout: StageLayout {
        var insets = safeInsets
        if let editingSafeTop { insets.top = editingSafeTop }
        var currentBarTop = barFrame.height > 0 ? barFrame.minY - screenFrame.minY : screenFrame.height
        if keyboardBarTop == nil, screenFrame.height > 0 {
            let top = KeyboardWarmer.keyboardTop(screenHeight: screenFrame.height) ?? screenFrame.height - KeyboardWarmer.typicalHeight
            // Before the keyboard has first come up for the field: where the bar will sit on it.
            currentBarTop = top - barHeightWithGap
        }
        return StageLayout(screen: screenFrame.size, safeArea: insets, barTop: keyboardBarTop ?? currentBarTop)
    }

    /// The text bar's height with the gap under it (its measured frame includes the gap): a
    /// 44 pt glass row unless a large text size makes the field taller.
    private var barHeightWithGap: CGFloat {
        barFrame.height > 0 ? barFrame.height : GlassSymbolButton.size + Self.barBottomGap
    }

    /// The live insets for the sign's controls (with the status bar hidden).
    private var signLayout: StageLayout {
        StageLayout(screen: screenFrame.size, safeArea: safeInsets, barTop: layout.barTop)
    }

    var body: some View {
        let layout = layout
        let scene = scene
        ZStack {
            // The table under Editing takes drags, for the back swipe from the leading edge (as a
            // navigation stack's was). Only while Editing is settled: never under the sign.
            if navigation.isSettledInEditingScreen, stage.isSettledInEditing {
                fullScreen {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                                .onEnded { value in
                                    navigation.dragEnded(start: value.startLocation, translation: value.translation)
                                }
                        )
                        .accessibilityHidden(true)
                }
            }

            // Measures the container safe area, ignoring the keyboard. (A geometry reader: a
            // geometry change modifier after `ignoresSafeArea` reports the unexpanded frame.)
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.frame(in: .global), initial: true) { _, frame in
                    safeFrame = frame
                    if !stage.isShouting { editingSafeTop = max(frame.minY - screenFrame.minY, 0) }
                }
            }
            .ignoresSafeArea(.keyboard)
            .accessibilityHidden(true)

            // Out of the tree once Options has settled (the field resigns and nothing of
            // Editing is left for VoiceOver or UI automation to find); back with the hand-off.
            if !navigation.isSettledInOptions {
                textBarLayer
                    .transition(.identity)
            }

            fullScreen { editingPreviewElement(layout: layout) }
            // Always in the tree, so the hand-off animates from where the paper is; on Options
            // it is simply not shown (and never fades: it appears and goes in the same frame as
            // the row's photograph goes and comes back).
            fullScreen { paper(layout: layout, scene: scene) }

            if stage.isShouting {
                fullScreen { signElement(scene: scene) }
                if let side = stage.side {
                    fullScreen { signChrome(side: side) }
                        // Leaving, the controls would stay where they were while the paper turns
                        // away from under them, so they go in the frame the move starts (a fade
                        // left the glass's own rim drawn for a frame or two after the rest).
                        .transition(.identity)
                }
            }
        }
        .tint(.white)
        .allowsHitTesting(isActive)
        .accessibilityHidden(!isActive)
        // Hidden once the sign is up and still: hiding them relays out the whole window, which
        // at the start of the move would stall its first frames. They come back as it leaves.
        .statusBarHidden(stage.isSignShown || stage.isTurning)
        .persistentSystemOverlays(stage.isSignShown || stage.isTurning ? .hidden : .automatic)
        .alert(
            saveProblem == .denied ? "Can't Save to Photos" : "Couldn't Save",
            isPresented: Binding(get: { saveProblem != nil }, set: { if !$0 { saveProblem = nil } }),
            presenting: saveProblem
        ) { problem in
            if problem == .denied {
                Button("Settings") { openSettings() }
                Button("OK", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: { problem in
            if problem == .denied {
                Text("Allow Silent Shout to add photos in Settings.")
            } else {
                Text("The shout could not be saved to your photo library.")
            }
        }
        .onAppear { loadSavedText() }
        .onChange(of: navigation.screen) { _, screen in
            // Arriving from Options: the original's Editing loaded the saved text on appearing.
            if screen == .editing {
                isBarDismissed = false
                loadSavedText()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            predictKeyboardBarTop(note)
        }
        .onChange(of: navigation.edgeSwipeCount) { _, _ in
            if navigation.isSettledInEditingScreen, stage.isSettledInEditing { backToOptions() }
        }
        .onChange(of: navigation.deviceOrientation) { _, orientation in
            if ShoutOrientationRule.startsShout(orientation) { startShout(.turn) }
        }
        .onChange(of: stage.isShouting) { _, shouting in
            // A sign that sleeps is not much of a sign (QUESTIONS.md).
            UIApplication.shared.isIdleTimerDisabled = shouting
            // The marquee runs from the start of the shout until the message changes or the
            // paper goes back to its row (the Editing card before that holds it still).
            if shouting { marqueeStart = CACurrentMediaTime() }
            controlsShown = false
            isExportExpanded = false
            // Back from the shout: the original re-ran its setup, reloading the saved text.
            if !shouting { loadSavedText() }
        }
        .onChange(of: draft) { _, _ in
            if !stage.isShouting { marqueeStart = nil }
        }
        .onChange(of: navigation.isSettledInOptions) { _, settled in
            if settled { marqueeStart = nil }
        }
        .onChange(of: PaperPictures.key(scene, size: layout.signSize, scale: displayScale), initial: true) { _, _ in
            // The full-size picture, ahead of the move that needs it: once typing pauses, or on
            // the next turn of the run loop after a change made on Options.
            let typing = navigation.isSettledInEditingScreen && stage.isSettledInEditing
            pictures.prepare(scene, size: layout.signSize, scale: displayScale, after: typing ? PaperPictures.typingPause : .zero)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, navigation.isShowingEditing { saveText() }
        }
        .onChange(of: isCovered) { _, covered in
            navigation.setShoutCovered(covered)
        }
        // Haptics: a light tap as the sign lands over the screen and as the card settles back,
        // and a success as "Saved to Photos" shows (the system setting governs all three).
        .sensoryFeedback(.impact(weight: .light), trigger: stage.isSignShown) { old, new in !old && new }
        .sensoryFeedback(.impact(weight: .light), trigger: stage.isSettledInEditing) { old, new in !old && new }
        .sensoryFeedback(.success, trigger: showsSavedNote) { old, new in !old && new }
    }

    // MARK: Layers

    /// A layer that spans the whole screen, safe areas and keyboard included, in screen points.
    private func fullScreen<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack(alignment: .topLeading) { content() }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
    }

    /// The text bar on the keyboard (it rides the keyboard down and up with the system's own
    /// animation). Hidden while the shout is up: the sign covers it, and a half turn would show
    /// it in the corners.
    private var textBarLayer: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            TextBar(
                text: $draft,
                wantsFocus: wantsFocus,
                onBack: backToOptions,
                onDone: { startShout(.done) }
            )
            .padding(.horizontal, Self.barSideMargin)
            .padding(.bottom, Self.barBottomGap)
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                barFrame = frame
                rememberKeyboardBarTop()
            }
        }
        // Arriving it fades in as the keyboard brings it up; leaving for Options it goes
        // quickly (`isBarDismissed`); starting a shout, the sign covers it.
        .opacity(stage.isShouting || !isActive || isBarDismissed ? 0 : 1)
        .allowsHitTesting(!stage.isShouting && isActive)
        .accessibilityHidden(stage.isShouting || !isActive)
    }

    /// The first time the keyboard comes up (arriving from Options), its final frame is known
    /// as it starts to rise: the card's place above the text bar is set from it at once, so the
    /// hand-off flies to where the card will rest rather than settling later.
    private func predictKeyboardBarTop(_ note: Notification) {
        guard screenFrame.height > 0,
              let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              end.height > 0, end.minY < screenFrame.maxY else { return }
        KeyboardWarmer.remember(keyboardTop: end.minY - screenFrame.minY, screenHeight: screenFrame.height)
        guard keyboardBarTop == nil else { return }
        // If the guess is off, `rememberKeyboardBarTop` settles the card once the bar is measured.
        keyboardBarTop = end.minY - barHeightWithGap - screenFrame.minY
    }

    /// The keyboard is up when the bar sits higher than it does on the home indicator.
    private func rememberKeyboardBarTop() {
        guard barFrame.height > 0, safeFrame.height > 0, !stage.isShouting else { return }
        let restingBottom = safeFrame.maxY - Self.barBottomGap
        guard barFrame.maxY < restingBottom - 1 else { return }
        let top = barFrame.minY - screenFrame.minY
        // Within a point of the predicted place (`predictKeyboardBarTop`): leave it.
        if let keyboardBarTop, abs(top - keyboardBarTop) < 1 { return }
        // When the keyboard changes height (another keyboard), the card settles into the space
        // above it.
        withAnimation(Motion.settle) { keyboardBarTop = top }
    }

    /// The card's VoiceOver element in Editing ("Preview", the message as its value).
    @ViewBuilder
    private func editingPreviewElement(layout: StageLayout) -> some View {
        if !stage.isShouting, isActive {
            let card = layout.cardFrame
            Color.clear
                .frame(width: card.width, height: card.height)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Preview")
                .accessibilityValue(draft)
                .accessibilityIdentifier(EditingAccessibilityID.preview)
                .offset(x: card.minX, y: card.minY)
        }
    }

    /// The paper: one moving object (`PaperView`, on Core Animation); under Reduce Motion, the
    /// card and the sign at rest, cross-faded (a half turn cross-fades between the two sides).
    @ViewBuilder
    private func paper(layout: StageLayout, scene: ShoutScene) -> some View {
        let picture = paperPicture(layout: layout, scene: scene)
        let marquee = scene.sizing == .scroll ? PaperMarquee(text: scene.text, font: scene.font, start: marqueeStart) : nil
        if stage.reducesMotion {
            PaperRepresentable(
                layout: layout, targets: PaperTargets(progress: 0, rotationDegrees: 0, handoff: 1), animates: false,
                lift: nil, liftImage: nil, picture: picture, marquee: marquee.map { var m = $0; m.start = nil; return m },
                displayScale: displayScale, isHidden: !isPaperShown
            )
            // The card stays under the sign while the sign fades in or out over it (fading both
            // at once would let the table show through half way).
            .opacity(isActive ? 1 : 0)
            if !stage.isSettledInEditing {
                ForEach(SignSide.allCases, id: \.self) { side in
                    PaperRepresentable(
                        layout: layout, targets: PaperTargets(progress: 1, rotationDegrees: side.rotationDegrees, handoff: 1), animates: false,
                        lift: nil, liftImage: nil, picture: picture, marquee: marquee, displayScale: displayScale
                    )
                    // A half turn: the side going away stays opaque underneath while the new
                    // side fades in on top, and goes once that has finished.
                    .opacity(stage.side == side || stage.isTurning ? 1 : 0)
                    .zIndex(stage.side == side ? 1 : 0)
                    .transition(.identity)
                }
            }
        } else {
            let lift = paperLift
            PaperRepresentable(
                layout: layout,
                targets: PaperTargets(
                    progress: stage.isShouting ? 1 : 0,
                    rotationDegrees: stage.side?.rotationDegrees ?? 0,
                    handoff: isActive ? 1 : 0
                ),
                lift: lift?.lift,
                liftImage: lift?.image,
                picture: picture,
                marquee: marquee,
                displayScale: displayScale,
                isHidden: !isPaperShown
            )
        }
    }

    /// The sign's picture for the paper. While the card rests in Editing (typing), a stand-in at
    /// the card's resolution may show until the full-size picture is ready; anywhere else the
    /// full-size picture shows (`PaperPictures`). Nothing while Options is settled in front.
    private func paperPicture(layout: StageLayout, scene: ShoutScene) -> PaperPicture? {
        _ = pictures.revision
        guard isPaperShown else { return nil }
        let resting = stage.isSettledInEditing && navigation.isSettledInEditingScreen
        return pictures.picture(
            for: scene, size: layout.signSize, scale: displayScale,
            liveScale: resting ? (layout.cardScale * displayScale).rounded(.up) : nil
        )
    }

    /// What the hand-off lifts from the Background row, and its picture.
    private var paperLift: (lift: PaperLift, image: UIImage)? {
        guard let row = navigation.rowPaper else { return nil }
        if row.page >= BackgroundRow.photoPage {
            let art = navigation.printArt.art(
                photo: settings.photoThumbnail, signSize: layout.signSize,
                artScale: row.artScale, displayScale: displayScale
            )
            return (PaperLift(
                style: settings.hasStoredPhoto ? .move : .crossFade,
                frame: row.frame, paperInImage: art.picture, imageSize: art.image.size
            ), art.image)
        }
        let texture = ShoutTexture.clamped(row.page)
        guard let image = UIImage(named: texture.carouselImageName) else { return nil }
        return (PaperLift(style: .move, frame: row.frame, paperInImage: texture.carouselPaperRect, imageSize: image.size), image)
    }

    /// The shout's message as one VoiceOver element over the whole screen (label: the message;
    /// value: "Scrolling" while the marquee moves), and the surface a tap anywhere lands on: it
    /// springs the controls in or out, or folds the export choices back.
    private func signElement(scene: ShoutScene) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(perform: tapSign)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(scene.text.isEmpty ? "No message" : scene.text)
            .accessibilityValue(isScrolling(scene) ? "Scrolling" : "")
            .accessibilityAddTraits(.isStaticText)
            .accessibilityHint(controlsShown ? "Double-tap to hide the controls." : "Double-tap to show the controls.")
            .accessibilityAction(.default, tapSign)
            .accessibilityIdentifier(ShoutAccessibilityID.text)
    }

    /// The controls and the saved note, in sign coordinates, turned with the sign.
    private func signChrome(side: SignSide) -> some View {
        let layout = signLayout
        let size = layout.signSize
        return ZStack(alignment: .topLeading) {
            if controlsShown {
                SignControls(
                    band: layout.controlBand(side),
                    signSize: size,
                    isExportExpanded: isExportExpanded,
                    actions: exportActions,
                    onDoubleBack: { navigation.endShout(.doubleBack) },
                    onBack: { navigation.endShout(.back) },
                    onExport: expandExport,
                    onAction: perform
                )
                .transition(reducesMotion ? .opacity : .opacity.combined(with: .offset(y: -12)))
            }
            if showsSavedNote {
                SavedNote()
                    .position(layout.savedNoteCenter(side))
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // During a half turn the sign grows to keep covering the screen; the controls step aside
        // (a quick fade) and come back on the other side once it has settled.
        .opacity(stage.isMoving ? 0 : 1)
        .animation(Motion.quickFade, value: stage.isMoving)
        // Glass over paper: the light appearance keeps symbols and labels dark and legible on the
        // white papers as on cardboard or a photo (the app is otherwise dark, over the table).
        .environment(\.colorScheme, .light)
        .rotationEffect(.degrees(side.rotationDegrees))
        .position(layout.screenCenter)
        .accessibilitySortPriority(1)
    }

    // MARK: Editing

    /// The keyboard is up whenever the card is settled in Editing. Leaving the shout, it comes
    /// back once the card has settled (the move's completion), so it does not rise over the
    /// still-large sign; starting, it goes down at once, with the move.
    private var wantsFocus: Bool {
        stage.isSettledInEditing && isActive && !navigation.isReturningToOptions && !navigation.isComposing
    }

    private func loadSavedText() {
        draft = settings.text ?? ""
    }

    private func saveText() {
        if settings.text != draft { settings.text = draft }
    }

    /// Done key or turning the phone: save, then start the shout (guarded against a second start).
    private func startShout(_ reason: ShoutStartReason) {
        guard !stage.isShouting, navigation.isShowingEditing else { return }
        saveText()
        navigation.startShout(reason)
    }

    /// The text bar's back button (and the edge swipe): save and go back to Options
    /// without shouting.
    private func backToOptions() {
        guard !stage.isShouting, navigation.isShowingEditing else { return }
        saveText()
        // The keyboard is about to drop the bar to the bottom of the screen, under itself; the
        // bar must be gone before the keyboard has uncovered it there, so it fades quickly
        // rather than with the hand-off's spring.
        withAnimation(Motion.barDismiss) { isBarDismissed = true }
        navigation.showOptions()
    }

    // MARK: The shout's controls

    /// Something covers the shout: a save in progress (the system's permission alert may be up)
    /// or its alert. Turning upright waits until it has gone (SPEC.md section 1).
    private var isCovered: Bool {
        isSaving || saveProblem != nil
    }

    private static let controlsAnimation = Motion.controls

    private func tapSign() {
        guard !isCovered else { return }
        withAnimation(Self.controlsAnimation) {
            if isExportExpanded {
                isExportExpanded = false
            } else {
                controlsShown.toggle()
            }
        }
    }

    private func expandExport() {
        withAnimation(Self.controlsAnimation) { isExportExpanded = true }
    }

    /// The picture both actions send: the sign as it is on screen, at the screen's pixel size
    /// (PLAN ruling 8), rendered before anything moves.
    private func exportData() -> Data? {
        ShoutExport.pngData(of: scene, size: layout.signSize, scale: displayScale)
    }

    private func perform(_ action: ExportAction) {
        switch action {
        case .saveToCameraRoll: saveToCameraRoll()
        case .sendInMessages: sendInMessages()
        }
    }

    /// The original saved with no feedback; the rewrite confirms briefly, or explains a refusal
    /// with a way to Settings (QUESTIONS.md).
    private func saveToCameraRoll() {
        withAnimation(Self.controlsAnimation) { isExportExpanded = false }
        guard let data = exportData() else {
            saveProblem = .failed
            return
        }
        isSaving = true
        let saver = ShoutExport.photoSaver
        Task { @MainActor in
            let result = await saver.save(data)
            isSaving = false
            switch result {
            case .saved: showSavedNote()
            case .denied, .failed: saveProblem = result
            }
        }
    }

    private func showSavedNote() {
        UIAccessibility.post(notification: .announcement, argument: SavedNote.text)
        withAnimation(Motion.noteIn) { showsSavedNote = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(Motion.noteOut) { showsSavedNote = false }
        }
    }

    /// The composer only comes in portrait, so the sign settles back into the card first and the
    /// composer comes up over Editing, with the picture rendered before anything moved.
    private func sendInMessages() {
        guard let data = exportData() else { return }
        navigation.beginComposing()
        let composer = composer
        let navigation = navigation
        navigation.endShout(.messages) {
            let presented = composer.present(imageData: data) { navigation.endComposing() }
            if !presented { navigation.endComposing() }
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func isScrolling(_ scene: ShoutScene) -> Bool {
        guard scene.sizing == .scroll else { return false }
        return ShoutRenderer.marqueeMotion(for: scene.text, font: scene.font, canvas: layout.canvas).scrolls
    }
}

/// The text bar (DESIGN.md, "Editing chrome"): a glass back button and the message field in a
/// glass capsule, sitting on the keyboard.
struct TextBar: View {
    @Binding var text: String
    let wantsFocus: Bool
    let onBack: () -> Void
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            GlassSymbolButton(symbol: "chevron.left", action: {
                onBack()
            })
                .accessibilityLabel("Back")
                .accessibilityHint("Saves your message and returns to the options.")
                .accessibilityIdentifier(EditingAccessibilityID.back)
            ShoutTextField(
                text: $text,
                wantsFocus: wantsFocus,
                accessibilityLabel: "Message",
                accessibilityIdentifier: EditingAccessibilityID.textField,
                onDone: onDone
            )
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .frame(minHeight: GlassSymbolButton.size)
            .glassEffect(.regular, in: .capsule)
        }
    }
}
