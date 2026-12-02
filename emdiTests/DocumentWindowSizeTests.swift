import CoreGraphics
import Testing
@testable import emdi

struct DocumentWindowSizeTests {
    @Test func isATallPage() {
        // A 14-inch MacBook Pro's usable area.
        let size = DocumentWindowSize.size(for: CGSize(width: 1512, height: 944), withContents: false)
        #expect(size.height > size.width)
        #expect(abs(size.height - 944 * 0.9) < 0.5)
    }

    @Test func makesRoomForTheTableOfContents() {
        let screen = CGSize(width: 2560, height: 1400)
        let plain = DocumentWindowSize.size(for: screen, withContents: false)
        let withContents = DocumentWindowSize.size(for: screen, withContents: true)
        #expect(withContents.width == plain.width + DocumentWindowSize.contentsWidth)
        #expect(withContents.height == plain.height)
    }

    @Test func staysOnSmallOrNarrowScreens() {
        let narrow = DocumentWindowSize.size(for: CGSize(width: 700, height: 1000), withContents: true)
        #expect(narrow.width <= 700 * 0.9)
        let tiny = DocumentWindowSize.size(for: CGSize(width: 300, height: 200), withContents: false)
        #expect(tiny.height >= DocumentWindowSize.minimum.height)
    }
}
