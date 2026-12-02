import Foundation

/// One heading of the document, as listed in the table of contents.
struct OutlineEntry: Equatable, Identifiable, Sendable {
    var level: Int
    /// The heading's text without its syntax (`#`, `**`, link destinations, …).
    var title: String
    /// The heading's source range, syntax included.
    var range: NSRange

    var id: Int { range.location }
}

/// The headings of a document, read from the spans the styler already produced: no second parse.
/// Pure and AppKit-free.
enum TableOfContents {
    static func entries(from spans: [StyleSpan], in text: String) -> [OutlineEntry] {
        let text = text as NSString
        let syntax = spans.filter { $0.kind == .syntax }.map(\.range).sorted { $0.location < $1.location }
        var entries: [OutlineEntry] = []
        var next = 0  // The first syntax range that may still fall in a later heading.
        for span in spans {
            guard case .heading(let level) = span.kind else { continue }
            let heading = span.range
            while next < syntax.count, NSMaxRange(syntax[next]) <= heading.location { next += 1 }
            // Copy the text between the syntax ranges inside the heading.
            var title = ""
            var cursor = heading.location
            var index = next
            while index < syntax.count, syntax[index].location < NSMaxRange(heading) {
                let range = syntax[index]
                if range.location > cursor {
                    title += text.substring(with: NSRange(location: cursor, length: range.location - cursor))
                }
                cursor = max(cursor, min(NSMaxRange(range), NSMaxRange(heading)))
                index += 1
            }
            if NSMaxRange(heading) > cursor {
                title += text.substring(with: NSRange(location: cursor, length: NSMaxRange(heading) - cursor))
            }
            // Setext headings can span lines; collapse every run of whitespace.
            title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !title.isEmpty else { continue }
            entries.append(OutlineEntry(level: level, title: title, range: heading))
        }
        return entries
    }
}
