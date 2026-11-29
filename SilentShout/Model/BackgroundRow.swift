import Foundation

/// The Background row on Options as a pure value (DESIGN.md, "Options screen"): three paper
/// pages and, fourth, the photo page. It says where the row rests and what the background is,
/// and how each thing the user can do changes both:
///
/// - Resting on a paper selects that paper; the stored photo is kept for later.
/// - Resting on the photo page with a photo stored selects the photo.
/// - Resting on the photo page with no photo leaves the previous paper selected until a
///   photo is chosen.
/// - Choosing a photo (the print's menu) makes it the background; the row is on the photo page.
/// - Removing the photo deletes it and falls back to the last paper; the row goes to that paper.
///
/// `OptionsView` applies the result to `ShoutSettings`; the unit tests drive it directly.
struct BackgroundRow: Equatable, Sendable {
    /// The photo page's index: after the three papers.
    static let photoPage = ShoutTexture.allCases.count
    static let pageCount = photoPage + 1

    /// Where the row rests (0...3).
    private(set) var page: Int
    /// The paper selected (and the one to fall back to while the photo is the background).
    private(set) var texture: ShoutTexture
    /// The stored photo is the background.
    private(set) var usesPhoto: Bool
    /// A photo is stored.
    private(set) var hasPhoto: Bool

    /// The row as the app starts: on the photo page while the photo is the background, else on
    /// the selected paper.
    init(texture: ShoutTexture, usesPhoto: Bool, hasPhoto: Bool) {
        self.texture = texture
        self.hasPhoto = hasPhoto
        self.usesPhoto = usesPhoto && hasPhoto
        page = self.usesPhoto ? Self.photoPage : texture.rawValue
    }

    /// The row resting on `page` (the user had moved it there earlier, and the settings say
    /// what is selected).
    init(page: Int, texture: ShoutTexture, usesPhoto: Bool, hasPhoto: Bool) {
        self.init(texture: texture, usesPhoto: usesPhoto, hasPhoto: hasPhoto)
        // Only the photo page can differ from the selected paper's page.
        if page >= Self.photoPage { self.page = Self.photoPage }
    }

    var isOnPhotoPage: Bool { page == Self.photoPage }

    /// The user moved the row to `page` (a swipe passing halfway, the row coming to rest, a
    /// page-indicator tap or a VoiceOver adjust). Out-of-range pages are clamped.
    mutating func show(page newPage: Int) {
        page = min(max(newPage, 0), Self.photoPage)
        if page < Self.photoPage {
            texture = .clamped(page)
            usesPhoto = false
        } else if hasPhoto {
            usesPhoto = true
        }
    }

    /// A photo was chosen or taken: it is stored and becomes the background.
    mutating func photoChosen() {
        hasPhoto = true
        usesPhoto = true
        page = Self.photoPage
    }

    /// Remove Photo: the stored photo is gone; the last paper is the background and the row
    /// goes back to it.
    mutating func photoRemoved() {
        hasPhoto = false
        usesPhoto = false
        page = texture.rawValue
    }
}
