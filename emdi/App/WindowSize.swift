import CoreGraphics

/// The size of a new document window: portrait, like a page, and as tall as the screen comfortably allows.
enum DocumentWindowSize {
    /// Width over height of the editor area.
    static let pageRatio: CGFloat = 0.75
    /// How much of the screen's usable height the window takes.
    static let screenShare: CGFloat = 0.9
    static let minimum = CGSize(width: 480, height: 360)
    /// Room added for the table of contents when it opens with the window.
    static let contentsWidth: CGFloat = 240

    /// `visible` is the screen area outside the menu bar and the Dock.
    static func size(for visible: CGSize, withContents: Bool) -> CGSize {
        let height = max(visible.height * screenShare, minimum.height)
        let page = max(height * pageRatio, minimum.width)
        let width = page + (withContents ? contentsWidth : 0)
        return CGSize(width: min(width, visible.width * screenShare), height: height)
    }
}
