import Foundation
import Testing
@testable import emdi

struct TableOfContentsTests {
    private func entries(_ text: String) -> [OutlineEntry] {
        TableOfContents.entries(from: MarkdownStyler.spans(for: text), in: text)
    }

    private func titles(_ text: String) -> [String] { entries(text).map(\.title) }

    @Test func listsHeadingsWithTheirLevels() {
        let result = entries("# One\n\ntext\n\n## Two\n\n### Three\n")
        #expect(result.map(\.title) == ["One", "Two", "Three"])
        #expect(result.map(\.level) == [1, 2, 3])
    }

    @Test func dropsTheSyntax() {
        #expect(titles("## Closed ##\n") == ["Closed"])
        #expect(titles("# A **bold** and *italic* `code`\n") == ["A bold and italic code"])
        #expect(titles("# See [the docs](https://example.com) now\n") == ["See the docs now"])
        #expect(titles("# ~~Old~~ new\n") == ["Old new"])
    }

    @Test func readsSetextHeadings() {
        let result = entries("Title\n=====\n\nSub\n---\n")
        #expect(result.map(\.title) == ["Title", "Sub"])
        #expect(result.map(\.level) == [1, 2])
    }

    @Test func skipsEmptyHeadingsAndCode() {
        #expect(titles("#\n\n```\n# not a heading\n```\n\n# Real\n") == ["Real"])
    }

    @Test func rangesAreUTF16() {
        let text = "Café ☕️ text\n\n## Été 🌞\n"
        let entry = try! #require(entries(text).first)
        #expect(entry.title == "Été 🌞")
        #expect((text as NSString).substring(with: entry.range) == "## Été 🌞")
    }
}
