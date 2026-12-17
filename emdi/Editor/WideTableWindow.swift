import AppKit

/// Shows a table too wide for the editor in a window of its own: at its natural width, up to the
/// screen's, scrolling sideways when even that is not enough. It is a read-only snapshot of the table,
/// styled by the same theme as the editor. It closes with Escape, ⌘W, or as soon as another window
/// (the document's, typically) becomes key.
@MainActor
final class WideTableWindow: NSObject, NSWindowDelegate {
    static let shared = WideTableWindow()

    private(set) var window: NSWindow?
    private var keyObserver: (any NSObjectProtocol)?

    /// Width the theme is told is available: far more than any table, so none is shrunk, clipped or stretched.
    static let unlimitedWidth: CGFloat = 100_000
    static let inset = NSSize(width: 24, height: 20)

    /// Opens `table` (its Markdown lines) in the window, replacing any table shown before. `anchor` is the
    /// table's rect on screen: the window opens with its top there, centered on `source`, inside the screen.
    func show(table: String, title: String, from source: NSWindow?, anchor: NSRect?) {
        close()
        let (scrollView, textView, size) = Self.makeContent(for: table)

        let screen = source?.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window = TableWindow(contentRect: NSRect(origin: .zero, size: size),
                                 styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                 backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.title = title
        window.backgroundColor = EditorPalette.background
        window.contentView = scrollView
        window.delegate = self
        window.contentMinSize = NSSize(width: 240, height: 80)

        // Fit the screen, then place: centered on the document window, top at the table's top.
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        let titleBar = frame.height - size.height
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        let centerX = source?.frame.midX ?? visible.midX
        frame.origin.x = min(max(centerX - frame.width / 2, visible.minX), visible.maxX - frame.width)
        let top = anchor.map { $0.maxY + titleBar + Self.inset.height } ?? visible.midY + frame.height / 2
        frame.origin.y = min(max(min(top, visible.maxY) - frame.height, visible.minY), visible.maxY - frame.height)
        window.setFrame(frame, display: false)

        self.window = window
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(textView)
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] notification in
            let other = notification.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self, let window = self.window, other !== window else { return }
                self.close()
            }
        }
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
        keyObserver = nil
        window = nil
    }

    /// A read-only text view showing `table` at its natural width, in a scroll view, and the content size
    /// that shows all of it.
    static func makeContent(for table: String) -> (NSScrollView, NSTextView, NSSize) {
        let textView = TableTextView(usingTextLayoutManager: true)
        let delegate = MarkdownLayoutDelegate()
        textView.textLayoutManager?.delegate = delegate
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = true
        textView.backgroundColor = EditorPalette.background
        textView.textContainerInset = inset
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.size = NSSize(width: unlimitedWidth, height: .greatestFiniteMagnitude)
        textView.string = table

        if let storage = textView.textStorage {
            let spans = MarkdownStyler.spans(for: table)
            // The selection is past the end, so no block is active and the table shows as a grid.
            let outside = NSRange(location: (table as NSString).length + 1, length: 0)
            MarkdownTheme.apply(spans, to: storage, selection: outside,
                                context: ThemeContext(availableWidth: unlimitedWidth, image: { _ in nil }))
        }

        // Measure the drawn grid, then narrow the container to it.
        var width: CGFloat = 0
        var height: CGFloat = 0
        if let layoutManager = textView.textLayoutManager {
            layoutManager.ensureLayout(for: layoutManager.documentRange)
            layoutManager.enumerateTextLayoutFragments(from: layoutManager.documentRange.location, options: []) { fragment in
                if let row = fragment as? TableRowLayoutFragment, let right = row.cellBorders.map(\.x).max() {
                    width = max(width, fragment.layoutFragmentFrame.minX + right)
                }
                height = max(height, fragment.layoutFragmentFrame.maxY)
                return true
            }
        }
        let padding = textView.textContainer?.lineFragmentPadding ?? 0
        let containerWidth = (width + 2 + padding).rounded(.up)
        textView.textContainer?.size = NSSize(width: containerWidth, height: .greatestFiniteMagnitude)
        textView.textLayoutManager.map { $0.ensureLayout(for: $0.documentRange) }

        let size = NSSize(width: containerWidth + 2 * inset.width, height: (height + 2 * inset.height).rounded(.up))
        textView.minSize = NSSize(width: size.width, height: 0)
        textView.maxSize = NSSize(width: size.width, height: .greatestFiniteMagnitude)
        textView.frame = NSRect(origin: .zero, size: size)

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = EditorPalette.background
        scrollView.documentView = textView
        objc_setAssociatedObject(textView, &layoutDelegateKey, delegate, .OBJC_ASSOCIATION_RETAIN)
        return (scrollView, textView, size)
    }
}

/// Keeps a text view's layout delegate alive for as long as the text view.
nonisolated(unsafe) private var layoutDelegateKey: UInt8 = 0

/// Escape closes the table window, as it closes a sheet or a Quick Look panel.
private final class TableWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

/// Escape in the text view would otherwise ask for completions.
private final class TableTextView: NSTextView {
    override func cancelOperation(_ sender: Any?) { window?.performClose(sender) }
}
