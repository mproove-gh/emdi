import AppKit
import Testing
@testable import emdi

/// The table of contents panel's model, and scrolling the editor to a heading from it.
@MainActor @Suite(.serialized)
struct OutlineTests {
    private func isolatedDefaults() -> UserDefaults {
        let name = "emdi.tests.outline.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func remembersWhetherThePanelIsOpen() {
        let defaults = isolatedDefaults()
        #expect(DocumentOutline(defaults: defaults).isShown == false)
        DocumentOutline(defaults: defaults).isShown = true
        #expect(DocumentOutline(defaults: defaults).isShown == true)
    }

    @Test func editorFillsTheEntriesAndFollowsEdits() throws {
        let outline = DocumentOutline(defaults: isolatedDefaults())
        let host = try EditorTestHost(text: "# One\n\ntext\n\n## Two\n", outline: outline)
        defer { host.close() }
        #expect(outline.entries.map(\.title) == ["One", "Two"])
        host.textView.setSelectedRange(NSRange(location: (host.textView.string as NSString).length, length: 0))
        host.textView.insertText("\n## Three\n", replacementRange: host.textView.selectedRange())
        #expect(outline.entries.map(\.title) == ["One", "Two", "Three"])
    }

    @Test func revealScrollsTheHeadingToTheTop() throws {
        let outline = DocumentOutline(defaults: isolatedDefaults())
        let host = try EditorTestHost(outline: outline)
        defer { host.close() }
        let reveal = try #require(outline.reveal)
        // Down to a far heading, then back up to an earlier one.
        for title in ["6. Tables", "3. Lists", "9. Long text"] {
            let entry = try #require(outline.entries.first { $0.title == title })
            reveal(entry)
            host.pump()
            // The heading's fragment starts at the top of the visible area.
            let fragment = try #require(host.fragment(at: entry.range.location))
            let visibleTop = host.textView.visibleRect.minY
            #expect(abs(fragment.layoutFragmentFrame.minY + host.textView.textContainerOrigin.y - visibleTop) < 1, "\(title)")
            let top = host.topOfView()
            #expect(top.char == entry.range.location, "\(title): top shows «\(top.line)»")
            // The caret is at the end of the heading's line.
            let caret = host.textView.selectedRange()
            #expect(caret.length == 0)
            #expect(caret.location == NSMaxRange(entry.range))
            // Nothing moves afterwards, when TextKit lays out the rest.
            host.pump(0.3)
            #expect(host.topOfView().y == top.y)
        }
    }
}
