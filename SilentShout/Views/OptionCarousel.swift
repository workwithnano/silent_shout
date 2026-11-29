import SwiftUI
import UIKit

/// One horizontal option carousel (SPEC.md section 3; DESIGN.md, "Options screen"): screen-wide
/// pages with the system's view-aligned paging, one page per swipe, so at rest only one object
/// shows. While the row moves, the incoming and outgoing objects scale and fade a little (a
/// scroll transition; without the scale under Reduce Motion). The choice is reported live, at
/// 50% of the way to the next page, as the original wrote it, and again when the row comes to
/// rest; a selection haptic ticks when it comes to rest on a different page.
///
/// The carousel is index based: `page` is where the model says the row rests (the stored
/// option, or the Background row's photo page) and `onChange` reports the page the user moved
/// it to. A change of `page` from outside (a page-indicator tap, a VoiceOver adjust, Remove
/// Photo) scrolls the row there.
///
/// Where it starts is the default scroll anchor's job, not `ScrollPosition`'s: on iOS 27, at
/// least, a `ScrollPosition` created with an id does not scroll there on the first layout (the
/// scroll view starts at offset 0 and the position goes on reporting the id it was given). With
/// equal pages, page `i` of `n` rests at `i / (n - 1)` of the scrollable width, so the anchor
/// puts the row on its page on the first layout, and again if the width changes later.
struct OptionCarousel<Page: View>: View {
    let title: String
    let identifier: String
    let pageWidth: CGFloat
    let pageHeight: CGFloat
    let count: Int
    let page: Int
    /// Spoken as the carousel's value.
    let value: String
    var reducesMotion = false
    /// The page indicator's identifier and its centre's distance below the row.
    let dotsIdentifier: String
    let dotsOffset: CGFloat
    /// Hidden from VoiceOver (Options behind the stage).
    var isHidden = false
    let onChange: (Int) -> Void
    let content: (Int) -> Page

    /// Only for moving the row after it is on screen.
    @State private var position = ScrollPosition(idType: Int.self)
    /// True from the moment the user touches the row until it comes to rest. Offset changes
    /// outside that window (the initial positioning, layout passes) are not choices.
    @State private var userDriven = false
    @State private var lastOffset: CGFloat = 0
    /// The page the row last came to rest on; the selection haptic fires when it changes.
    @State private var restedPage: Int?

    init(
        title: String,
        identifier: String,
        pageWidth: CGFloat,
        pageHeight: CGFloat,
        count: Int,
        page: Int,
        value: String,
        reducesMotion: Bool = false,
        dotsIdentifier: String,
        dotsOffset: CGFloat,
        isHidden: Bool = false,
        onChange: @escaping (Int) -> Void,
        @ViewBuilder content: @escaping (Int) -> Page
    ) {
        self.title = title
        self.identifier = identifier
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.count = count
        self.page = page
        self.value = value
        self.reducesMotion = reducesMotion
        self.dotsIdentifier = dotsIdentifier
        self.dotsOffset = dotsOffset
        self.isHidden = isHidden
        self.onChange = onChange
        self.content = content
    }

    var body: some View {
        ZStack {
            // The carousel for VoiceOver and UI tests: one adjustable element over the whole
            // row. It takes no touches, so drags reach the scroll view underneath.
            Color.clear
                .frame(width: pageWidth, height: pageHeight)
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue(value)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: choose(page + 1)
                    case .decrement: choose(page - 1)
                    @unknown default: break
                    }
                }
                .accessibilityIdentifier(identifier)
            scrollView
        }
        .frame(width: pageWidth, height: pageHeight)
        .overlay(alignment: .bottom) {
            PageIndicator(count: count, current: page, identifier: dotsIdentifier, isHidden: isHidden, onSelect: choose)
                .frame(height: PageIndicator.height)
                // A hosted UIKit view gets the keyboard's avoidance of its own; Options keeps
                // still while Editing's keyboard comes and goes.
                .ignoresSafeArea(.keyboard)
                .offset(y: dotsOffset + PageIndicator.height / 2)
        }
        .onChange(of: page) { _, newPage in
            guard !userDriven else { return }
            withAnimation(.smooth(duration: 0.35)) { position.scrollTo(id: newPage) }
        }
        .sensoryFeedback(.selection, trigger: restedPage) { old, new in
            old != nil && new != nil && old != new
        }
        .onAppear { restedPage = page }
    }

    /// Moves to `newPage` (clamped) as a choice: a VoiceOver adjust or a page-indicator tap.
    func choose(_ newPage: Int) {
        let clamped = min(max(newPage, 0), count - 1)
        guard clamped != page else { return }
        onChange(clamped)
        restedPage = clamped
    }

    private var scrollView: some View {
        // Captured by value: the transition's closure must not capture the generic view.
        let scales = !reducesMotion
        return ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    content(index)
                        .frame(width: pageWidth, height: pageHeight)
                        .scrollTransition(.interactive, axis: .horizontal) { view, phase in
                            view
                                .scaleEffect(scales ? CarouselPaging.scaleWhileScrolling(distance: phase.value) : 1)
                                .opacity(CarouselPaging.opacityWhileScrolling(distance: phase.value))
                        }
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .defaultScrollAnchor(startAnchor, for: .initialOffset)
        .defaultScrollAnchor(startAnchor, for: .sizeChanges)
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, offset in
            lastOffset = offset
            if userDriven { report(forOffset: offset) }
        }
        .onScrollPhaseChange { _, phase in
            switch phase {
            case .interacting, .decelerating:
                userDriven = true
            case .idle:
                if userDriven {
                    let rested = report(forOffset: lastOffset)
                    restedPage = rested
                }
                userDriven = false
            case .tracking, .animating:
                break
            @unknown default:
                break
            }
        }
        .frame(width: pageWidth, height: pageHeight)
        .clipped()
    }

    /// Where the row rests: page `i` of `n` at `i / (n - 1)` of the scrollable width.
    private var startAnchor: UnitPoint {
        guard count > 1 else { return .leading }
        let clamped = min(max(page, 0), count - 1)
        return UnitPoint(x: CGFloat(clamped) / CGFloat(count - 1), y: 0.5)
    }

    @discardableResult
    private func report(forOffset offset: CGFloat) -> Int {
        let index = CarouselPaging.page(forOffset: offset, pageWidth: pageWidth, count: count)
        if index != page { onChange(index) }
        return index
    }
}

/// The system page indicator (`UIPageControl`) under a carousel: one dot per page, the current
/// one lit. Tapping it moves one page, as the system control does, and the carousel follows
/// (the original's page control was not connected; the system one is a control, so it works).
/// SwiftUI has no stand-alone page indicator, hence the bridge.
struct PageIndicator: UIViewRepresentable {
    /// The system control's height.
    static let height: CGFloat = 26

    let count: Int
    let current: Int
    let identifier: String
    /// Hidden from VoiceOver (Options behind the stage).
    var isHidden = false
    let onSelect: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    func makeUIView(context: Context) -> UIPageControl {
        let control = UIPageControl()
        control.hidesForSinglePage = true
        control.pageIndicatorTintColor = UIColor.white.withAlphaComponent(0.35)
        control.currentPageIndicatorTintColor = .white
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        control.accessibilityIdentifier = identifier
        control.setContentHuggingPriority(.required, for: .horizontal)
        return control
    }

    func updateUIView(_ control: UIPageControl, context: Context) {
        context.coordinator.onSelect = onSelect
        // SwiftUI's accessibility hiding does not reach into a UIKit view; follow it here.
        control.isAccessibilityElement = !isHidden
        if control.numberOfPages != count { control.numberOfPages = count }
        if control.currentPage != current { control.currentPage = current }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPageControl, context: Context) -> CGSize? {
        uiView.size(forNumberOfPages: count)
    }

    @MainActor
    final class Coordinator: NSObject {
        var onSelect: (Int) -> Void

        init(onSelect: @escaping (Int) -> Void) {
            self.onSelect = onSelect
        }

        @objc func changed(_ control: UIPageControl) {
            onSelect(control.currentPage)
        }
    }
}
