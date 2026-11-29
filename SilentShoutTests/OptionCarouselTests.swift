import SwiftUI
import Testing
import UIKit
@testable import SilentShout

/// Where an `OptionCarousel` rests when it first appears, read from the `UIScrollView` SwiftUI
/// draws it with. The carousel is hosted in a window of its own, laid out synchronously.
@Suite("Option carousel start position", .serialized)
@MainActor
struct OptionCarouselTests {
    @Observable
    @MainActor
    final class Model {
        var width: CGFloat
        var count: Int
        var page: Int
        /// Every page the carousel reported.
        var writes: [Int] = []

        init(width: CGFloat, count: Int = 3, page: Int) {
            self.width = width
            self.count = count
            self.page = page
        }
    }

    struct Harness: View {
        let model: Model

        var body: some View {
            OptionCarousel(
                title: "Writing tool",
                identifier: "carousel",
                pageWidth: model.width,
                pageHeight: 100,
                count: model.count,
                page: model.page,
                value: "",
                dotsIdentifier: "dots",
                dotsOffset: 10,
                onChange: { page in
                    model.page = page
                    model.writes.append(page)
                }
            ) { page in
                Image(ShoutFont.clamped(page).carouselImageName)
            }
        }
    }

    /// A window showing the carousel, and its scroll view after one synchronous layout.
    @MainActor
    private final class Host {
        let window: UIWindow
        let controller: UIHostingController<Harness>

        init(_ model: Model) throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 440, height: 200)
            controller = UIHostingController(rootView: Harness(model: model))
            window.rootViewController = controller
            window.isHidden = false
            layout()
        }

        func layout() {
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
        }

        var scrollView: UIScrollView? { Self.firstScrollView(in: controller.view) }

        func close() { window.isHidden = true }

        private static func firstScrollView(in view: UIView) -> UIScrollView? {
            if let scrollView = view as? UIScrollView { return scrollView }
            for subview in view.subviews {
                if let found = firstScrollView(in: subview) { return found }
            }
            return nil
        }
    }

    /// Layout works in fractions of a pixel; a page off would be hundreds of points.
    private static func isClose(_ value: CGFloat, _ expected: CGFloat) -> Bool {
        abs(value - expected) < 1
    }

    @Test(arguments: [CGFloat(320), 375, 402, 440], [0, 1, 2])
    func startsOnTheStoredPage(width: CGFloat, page: Int) throws {
        let model = Model(width: width, page: page)
        let host = try Host(model)
        defer { host.close() }
        let scrollView = try #require(host.scrollView)
        #expect(Self.isClose(scrollView.contentOffset.x, width * CGFloat(page)))
        #expect(model.writes.isEmpty, "positioning is not a choice")
    }

    /// The first layout pass can come before the page width is known (0); the carousel still
    /// ends on the stored page once it is.
    @Test func startsOnTheStoredPageWhenTheWidthArrivesLate() throws {
        let model = Model(width: 0, page: 2)
        let host = try Host(model)
        defer { host.close() }
        model.width = 402
        host.layout()
        let scrollView = try #require(host.scrollView)
        #expect(Self.isClose(scrollView.contentSize.width, 402 * 3))
        #expect(Self.isClose(scrollView.contentOffset.x, 402 * 2))
        #expect(model.writes.isEmpty)
    }

    /// The Background row has four pages; with the photo in use it starts on the fourth.
    @Test(arguments: [CGFloat(375), 402, 440])
    func startsOnThePhotoPage(width: CGFloat) throws {
        let model = Model(width: width, count: BackgroundRow.pageCount, page: BackgroundRow.photoPage)
        let host = try Host(model)
        defer { host.close() }
        let scrollView = try #require(host.scrollView)
        #expect(Self.isClose(scrollView.contentSize.width, width * 4))
        #expect(Self.isClose(scrollView.contentOffset.x, width * 3))
        #expect(model.writes.isEmpty)
    }

    /// Paging is view aligned with one page per swipe, and pages are the row's full width, so
    /// at rest no neighbour shows: every resting offset is a whole page.
    @Test func pagesAreTheRowsWidth() throws {
        let model = Model(width: 402, count: 4, page: 1)
        let host = try Host(model)
        defer { host.close() }
        let scrollView = try #require(host.scrollView)
        #expect(Self.isClose(scrollView.bounds.width, 402))
        #expect(Self.isClose(scrollView.contentOffset.x.truncatingRemainder(dividingBy: 402), 0))
    }
}
