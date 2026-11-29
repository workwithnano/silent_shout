import Testing
import UIKit
@testable import SilentShout

/// Unit tests run hosted in the app, so `Bundle.main` is the app bundle and the fonts listed
/// in its UIAppFonts are registered.
@Suite("Bundled fonts and images")
struct BundleResourceTests {
    // MARK: Fonts (SPEC.md open point 1)

    @Test(arguments: ShoutFont.allCases)
    func everyFontResolves(font: ShoutFont) {
        #expect(UIFont(name: font.fontName, size: 20) != nil, "\(font.fontName) is not registered")
    }

    /// The names iOS registers for the bundled files, read from UIFont at runtime.
    @Test func registeredFontNames() {
        #expect(UIFont.familyNames.contains("Later On"))
        #expect(UIFont.fontNames(forFamilyName: "Later On") == ["lateron"])
        #expect(UIFont.familyNames.contains("Kristi"))
        #expect(UIFont.fontNames(forFamilyName: "Kristi") == ["Kristi"])
        #expect(UIFont(name: "lateron", size: 20)?.familyName == "Later On")
        #expect(UIFont(name: "Kristi", size: 20)?.familyName == "Kristi")
    }

    @Test func bundledFontFilesArePresent() {
        for file in ShoutFont.allCases.compactMap(\.fileName) {
            let parts = file.split(separator: ".")
            #expect(Bundle.main.url(forResource: String(parts[0]), withExtension: String(parts[1])) != nil, "\(file) missing")
        }
        let appFonts = Bundle.main.object(forInfoDictionaryKey: "UIAppFonts") as? [String]
        #expect(Set(appFonts ?? []) == ["later_on.ttf", "Kristi.ttf"])
    }

    @Test func soundFileIsNotBundled() {
        #expect(Bundle.main.url(forResource: "swish", withExtension: "caf") == nil)
    }

    // MARK: Images

    /// Every image name the app's code uses, from its image enums. The asset catalog holds these
    /// and nothing else (the 2011 chrome, sizing frames and preview textures were removed in M3;
    /// the originals stay in `assets/`).
    static var allImageNames: [String] {
        ShoutTexture.allCases.flatMap { [$0.shoutImageName, $0.carouselImageName] }
            + ShoutFont.allCases.map(\.carouselImageName)
            + ChromeImage.allCases.map(\.rawValue)
    }

    @Test func everyImageLoadsFromTheAssetCatalog() {
        let missing = Self.allImageNames.filter { UIImage(named: $0) == nil }
        #expect(missing.isEmpty, "missing images: \(missing)")
        #expect(Self.allImageNames.count == 6 + 3 + ChromeImage.allCases.count)
    }

    /// The launch screen shows the table the app draws first, so the hand-over does not move it.
    @Test func theLaunchScreenShowsTheTable() throws {
        let launch = try #require(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any])
        #expect(launch["UIImageName"] as? String == ChromeImage.table.rawValue)
    }

    /// Removed art stays out of the bundle.
    @Test(arguments: ["btns_next_UP", "help_bubble-writingtool", "scale_00000", "Scroll-Your-Note_00039",
                      "toolbar_Textfield", "bkgrd_texture-previewnotecard", "icon-texture_camera", "poster_001", "bkgrnd_main"])
    func removedArtIsGone(name: String) {
        #expect(UIImage(named: name) == nil)
    }

    /// Art keeps its original point size (1x pixels), so layouts can use SPEC.md's numbers.
    @Test(arguments: [
        ("bkgrd_texture-notecards", CGSize(width: 480, height: 320)),
        ("icon-texture_notecard", CGSize(width: 200, height: 100)),
        ("icon-lettering_pencil", CGSize(width: 200, height: 100)),
        // The table: 2 by 3 copies of the 320x457 trimmed art.
        ("table", CGSize(width: 640, height: 1371)),
    ])
    func imagePointSizes(name: String, size: CGSize) {
        #expect(UIImage(named: name)?.size == size)
    }
}
