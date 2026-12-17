import AppKit
import QuickLookUI
import UniformTypeIdentifiers

/// Carries a `FormatCommand` through the responder chain from the SwiftUI Format menu.
final class FormatCommandSender: NSObject {
    let command: FormatCommand

    init(_ command: FormatCommand) {
        self.command = command
    }
}

/// The editor's text view: adds the formatting commands and puts them at the top of the context menu.
final class MarkdownTextView: NSTextView {
    // MARK: Code block copy button

    /// Source ranges of the code blocks, set by the coordinator after each parse.
    var codeBlockRanges: [NSRange] = [] {
        didSet { hideCopyButton() }
    }

    private var hoveredCodeBlock: NSRange?
    private var hoverTrackingArea: NSTrackingArea?

    private lazy var copyButton: CopyCodeButton = {
        let button = CopyCodeButton(frame: .zero)
        button.target = self
        button.action = #selector(copyHoveredCodeBlock)
        button.toolTip = "Copy Code"
        button.setAccessibilityLabel("Copy Code")
        button.isHidden = true
        addSubview(button)
        return button
    }()

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        showCopyButton(at: point)
        showExpandButton(at: point)
        if isOverControl(point) { NSCursor.arrow.set() }
        updateLinkCursor(at: point, flags: event.modifierFlags)
    }

    override func cursorUpdate(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isOverControl(point) {
            NSCursor.arrow.set()
        } else if event.modifierFlags.contains(.command), linkRange(at: point) != nil {
            NSCursor.pointingHand.set()
        } else {
            super.cursorUpdate(with: event)
        }
    }

    /// Checkboxes and the copy button are clicked, not typed in: they get the arrow, not the I-beam.
    func isOverControl(_ point: NSPoint) -> Bool {
        (!copyButton.isHidden && copyButton.frame.contains(point))
            || (!expandButton.isHidden && expandButton.frame.contains(point))
            || checkbox(at: point) != nil
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hideCopyButton()
        hideExpandButton()
    }

    /// Shows the button at the top right of the code block under `point`, if any.
    private func showCopyButton(at point: NSPoint) {
        guard let layoutManager = textLayoutManager, let content = layoutManager.textContentManager else { return }
        let origin = textContainerOrigin
        let containerPoint = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = layoutManager.textLayoutFragment(for: containerPoint),
              fragment is CodeBlockLayoutFragment else {
            hideCopyButton()
            return
        }
        let offset = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
        guard let block = codeBlockRanges.first(where: { offset >= $0.location && offset <= NSMaxRange($0) }) else {
            hideCopyButton()
            return
        }
        guard block != hoveredCodeBlock || copyButton.isHidden else { return }

        guard let start = content.location(content.documentRange.location, offsetBy: block.location),
              let first = layoutManager.textLayoutFragment(for: start) else { return }
        let containerWidth = textContainer?.size.width ?? bounds.width
        let fonts = EditorFonts()
        let label = MarkdownTheme.copyLabel(fonts: fonts, copied: false)
        if let header = first as? CodeBlockLayoutFragment, header.edges.contains(.header), let line = header.textLineFragments.first {
            // Over the header's drawn Copy label, in the text color.
            let midY = origin.y + header.layoutFragmentFrame.minY + line.typographicBounds.midY
            let rect = CodeBlockLayoutFragment.copyRect(for: label, panelMaxX: origin.x + containerWidth, midY: midY)
            copyButton.frame = rect.insetBy(dx: -5, dy: -3)
        } else {
            // An indented block has no header: the button goes in its top right corner.
            let lineTop = first.layoutFragmentFrame.minY + (first.textLineFragments.first?.typographicBounds.minY ?? 0)
            let rect = CodeBlockLayoutFragment.copyRect(for: label, panelMaxX: origin.x + containerWidth, midY: origin.y + lineTop + 6)
            copyButton.frame = rect.insetBy(dx: -5, dy: -3)
        }
        copyButton.fonts = fonts
        copyButton.copied = false
        copyButton.isHidden = false
        hoveredCodeBlock = block
    }

    private func hideCopyButton() {
        hoveredCodeBlock = nil
        copyButton.isHidden = true
    }

    @objc private func copyHoveredCodeBlock() {
        guard let block = hoveredCodeBlock, NSMaxRange(block) <= (string as NSString).length else { return }
        let code = CodeBlockText.content(of: (string as NSString).substring(with: block))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)

        copyButton.copied = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            self?.copyButton.copied = false
        }
    }

    // MARK: Wide table button

    /// Source ranges of the tables, set by the coordinator after each parse.
    var tableRanges: [NSRange] = [] {
        didSet { hideExpandButton() }
    }

    private var hoveredTable: NSRange?

    private lazy var expandButton: ExpandTableButton = {
        let button = ExpandTableButton(frame: .zero)
        button.target = self
        button.action = #selector(showHoveredTable)
        button.toolTip = "Show Full Table"
        button.setAccessibilityLabel("Show Full Table")
        button.isHidden = true
        addSubview(button)
        return button
    }()

    /// Over a table cut at the column's edge, shows the button that opens it in full,
    /// at the right end of its header row.
    private func showExpandButton(at point: NSPoint) {
        guard let layoutManager = textLayoutManager, let content = layoutManager.textContentManager else { return }
        let origin = textContainerOrigin
        let containerPoint = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = layoutManager.textLayoutFragment(for: containerPoint) as? TableRowLayoutFragment,
              fragment.isClipped else {
            hideExpandButton()
            return
        }
        let offset = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
        guard let table = tableRanges.first(where: { offset >= $0.location && offset < NSMaxRange($0) }) else {
            hideExpandButton()
            return
        }
        guard table != hoveredTable || expandButton.isHidden else { return }
        guard let start = content.location(content.documentRange.location, offsetBy: table.location),
              let header = layoutManager.textLayoutFragment(for: start),
              let line = header.textLineFragments.first else { return }
        let containerWidth = textContainer?.size.width ?? bounds.width
        let side = ExpandTableButton.side
        let midY = origin.y + header.layoutFragmentFrame.minY + line.typographicBounds.midY
        expandButton.frame = NSRect(x: origin.x + containerWidth - side - 4, y: (midY - side / 2).rounded(),
                                    width: side, height: side)
        expandButton.isHidden = false
        hoveredTable = table
    }

    private func hideExpandButton() {
        hoveredTable = nil
        expandButton.isHidden = true
    }

    /// Opens the hovered table in its own window, at full width.
    @objc func showHoveredTable() {
        guard let table = hoveredTable, NSMaxRange(table) <= (string as NSString).length else { return }
        let text = string as NSString
        let lines = text.lineRange(for: table)
        var anchor: NSRect?
        if let layoutManager = textLayoutManager, let content = layoutManager.textContentManager,
           let start = content.location(content.documentRange.location, offsetBy: table.location),
           let header = layoutManager.textLayoutFragment(for: start), let window {
            let frame = header.layoutFragmentFrame.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            anchor = window.convertToScreen(convert(frame, to: nil))
        }
        let name = window?.title ?? ""
        hideExpandButton()
        WideTableWindow.shared.show(table: text.substring(with: lines).trimmingCharacters(in: .newlines),
                                    title: name.isEmpty ? "Table" : "\(name) – Table", from: window, anchor: anchor)
    }

    // MARK: Links

    /// Source ranges of the links and images, set by the coordinator after each parse.
    var linkRanges: [NSRange] = []

    /// The link drawn under `point`, from the drawn text segments, so hidden syntax doesn't count.
    func linkRange(at point: NSPoint) -> NSRange? {
        guard let layoutManager = textLayoutManager, let content = layoutManager.textContentManager else { return nil }
        let origin = textContainerOrigin
        let containerPoint = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = layoutManager.textLayoutFragment(for: containerPoint) else { return nil }
        let start = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
        let end = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.endLocation)
        var found: NSRange?
        for link in linkRanges where link.location < end && NSMaxRange(link) > start {
            guard let from = content.location(content.documentRange.location, offsetBy: link.location),
                  let to = content.location(from, offsetBy: link.length),
                  let range = NSTextRange(location: from, end: to) else { continue }
            layoutManager.enumerateTextSegments(in: range, type: .standard, options: []) { _, rect, _, _ in
                if rect.insetBy(dx: 0, dy: -2).contains(containerPoint) {
                    // The innermost one wins (a link around an image).
                    if found == nil || link.length < found!.length { found = link }
                    return false
                }
                return true
            }
        }
        return found
    }

    private func updateLinkCursor(at point: NSPoint, flags: NSEvent.ModifierFlags) {
        guard !isOverControl(point) else { return }
        if flags.contains(.command), linkRange(at: point) != nil {
            NSCursor.pointingHand.set()
        } else if flags.contains(.command) || NSCursor.current == NSCursor.pointingHand {
            NSCursor.iBeam.set()
        }
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if visibleRect.contains(point) { updateLinkCursor(at: point, flags: event.modifierFlags) }
    }

    /// Opens the link under `point`: web and mail links with the system, Markdown files in emdi,
    /// other files with their app, `#anchors` by moving to the heading. Returns whether a link
    /// was there; a link that leads nowhere beeps.
    private func openLink(at point: NSPoint) -> Bool {
        guard let range = linkRange(at: point) else { return false }
        let text = string
        guard let link = LinkTarget.link(at: range.location, in: text) else { return false }
        switch LinkTarget.resolve(link.destination, relativeTo: documentURL) {
        case .url(let url):
            NSWorkspace.shared.open(url)
        case .file(let url):
            guard FileManager.default.fileExists(atPath: url.path) else {
                NSSound.beep()
                break
            }
            if ["md", "markdown"].contains(url.pathExtension.lowercased()) {
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
            } else {
                NSWorkspace.shared.open(url)
            }
        case .anchor(let anchor):
            if let heading = LinkTarget.heading(forAnchor: anchor, in: text) {
                setSelectedRange(NSRange(location: NSMaxRange(heading), length: 0))
                scrollRangeToVisible(heading)
            } else {
                NSSound.beep()
            }
        case nil:
            NSSound.beep()
        }
        return true
    }

    /// Scrolls so the line holding `offset` is at the top of the visible area, or as close as the end
    /// of the document allows.
    func scrollToTop(ofCharacterAt offset: Int) {
        guard let layoutManager = textLayoutManager, let content = layoutManager.textContentManager,
              let scrollView = enclosingScrollView,
              let location = content.location(content.documentRange.location, offsetBy: offset) else { return }
        // TextKit 2 only estimates the height of what it hasn't laid out: lay out everything above first,
        // otherwise the heading isn't where its fragment says.
        if let above = NSTextRange(location: content.documentRange.location, end: location) {
            layoutManager.ensureLayout(for: above)
        }
        // Below it, lay out at least a screenful too: an estimated height there (images aren't counted)
        // makes the document look shorter, and scrolling stops before the heading reaches the top.
        let clip = scrollView.contentView
        var top: CGFloat?
        layoutManager.enumerateTextLayoutFragments(from: location, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            if top == nil { top = frame.minY }
            return frame.maxY < (top ?? frame.minY) + clip.bounds.height
        }
        // Grows the view to the measured height: scrolling is clamped to the view's current size.
        layoutManager.textViewportLayoutController.layoutViewport()
        guard let fragment = layoutManager.textLayoutFragment(for: location) else { return }
        // The heading's own space above it is inside its fragment and gives it some room under the top edge.
        let target = NSRect(origin: NSPoint(x: clip.bounds.minX, y: fragment.layoutFragmentFrame.minY + textContainerOrigin.y),
                            size: clip.bounds.size)
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    // MARK: Task checkboxes

    /// Hidden `- [ ] ` prefixes of the task items, set by the coordinator after each parse.
    var taskPrefixRanges: [NSRange] = []
    /// Hidden `> ` prefixes of the quote lines, set by the coordinator after each parse.
    var quotePrefixRanges: [NSRange] = []

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if toggleTask(at: point) { return }
        if event.clickCount == 1, event.modifierFlags.intersection([.shift, .command, .option, .control]) == .command,
           openLink(at: point) {
            return
        }
        if event.clickCount == 2, let url = imageURL(at: point) {
            showQuickLook(for: url)
            return
        }
        let plainClick = event.clickCount == 1 && event.modifierFlags.intersection([.shift, .command, .option]).isEmpty
        let cell = plainClick ? tableCell(at: point) : nil
        super.mouseDown(with: event)  // Tracks the mouse until it is released.
        let text = string as NSString
        if let cell, selectedRange().length == 0, NSMaxRange(cell) <= text.length {
            let caret = TableEditing.caret(forClickIn: cell, of: text, at: selectedRange().location)
            if caret != selectedRange().location { setSelectedRange(NSRange(location: caret, length: 0)) }
        }
    }

    /// The table cell drawn under `point`, found from the drawn borders rather than the character
    /// under the pointer: the wide padding of a cell is the kern of its hidden pipes.
    private func tableCell(at point: NSPoint) -> NSRange? {
        guard let layoutManager = textLayoutManager, let content = layoutManager.textContentManager else { return nil }
        let origin = textContainerOrigin
        let containerPoint = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = layoutManager.textLayoutFragment(for: containerPoint) as? TableRowLayoutFragment,
              let border = fragment.cellBorders.last(where: { $0.x <= containerPoint.x - fragment.layoutFragmentFrame.minX })
        else { return nil }
        let paragraphStart = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
        let cellStart = paragraphStart + border.pipeIndex + 1
        return tableCells.first { $0.range.location == cellStart }?.range
    }

    /// The task item whose drawn checkbox is under `point`.
    private func checkbox(at point: NSPoint) -> TaskLayoutFragment? {
        guard let layoutManager = textLayoutManager else { return nil }
        let origin = textContainerOrigin
        let containerPoint = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = layoutManager.textLayoutFragment(for: containerPoint) as? TaskLayoutFragment else {
            return nil
        }
        let frame = fragment.layoutFragmentFrame
        let hitArea = fragment.checkboxRect.offsetBy(dx: frame.minX, dy: frame.minY).insetBy(dx: -4, dy: -4)
        return hitArea.contains(containerPoint) ? fragment : nil
    }

    /// Toggles `[ ]` ↔ `[x]` when `point` is on a drawn checkbox. Returns whether it was.
    private func toggleTask(at point: NSPoint) -> Bool {
        guard let content = textLayoutManager?.textContentManager, let fragment = checkbox(at: point) else { return false }
        let paragraphStart = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
        let prefix = NSRange(location: paragraphStart + fragment.prefixRange.location, length: fragment.prefixRange.length)
        let text = string as NSString
        guard NSMaxRange(prefix) <= text.length else { return false }
        let bracket = text.range(of: "[", range: prefix)
        guard bracket.location != NSNotFound, bracket.location + 1 < NSMaxRange(prefix) else { return false }
        let mark = NSRange(location: bracket.location + 1, length: 1)
        let isChecked = text.substring(with: mark) != " "
        // The caret stays where it was, possibly far away: don't scroll back to it.
        apply(TextEdit(range: mark, replacement: isChecked ? " " : "x", selection: selectedRange()),
              actionName: isChecked ? "Uncheck Task" : "Check Task", scrollsToSelection: false)
        return true
    }

    /// Backspace right after a hidden task prefix removes the whole prefix, like deleting the checkbox.
    override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, let prefix = taskPrefixRanges.first(where: { NSMaxRange($0) == selection.location }) {
            apply(TextEdit(range: prefix, replacement: "", selection: NSRange(location: prefix.location, length: 0)),
                  actionName: "Delete Checkbox")
            return
        }
        // Right after a hidden quote prefix, Backspace removes one quote level (the last `>` and its space).
        if selection.length == 0, let prefix = quotePrefixRanges.first(where: { NSMaxRange($0) == selection.location }) {
            let text = string as NSString
            let last = text.range(of: ">", options: .backwards, range: prefix)
            if last.location != NSNotFound {
                let removed = NSRange(location: last.location, length: NSMaxRange(prefix) - last.location)
                apply(TextEdit(range: removed, replacement: "", selection: NSRange(location: last.location, length: 0)),
                      actionName: "Remove Quote Level")
                return
            }
        }
        super.deleteBackward(sender)
    }

    // MARK: Dropping images

    /// The document's file, set by the coordinator, so dropped images get a relative path.
    var documentURL: URL?

    private static let imageReadingOptions: [NSPasteboard.ReadingOptionKey: Any] = [
        .urlReadingFileURLsOnly: true,
        .urlReadingContentsConformToTypes: [UTType.image.identifier],
    ]

    private func droppedImageURLs(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: Self.imageReadingOptions) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        droppedImageURLs(sender).isEmpty ? super.draggingEntered(sender) : .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingUpdated(sender)  // keeps the drop caret moving with the pointer
        return droppedImageURLs(sender).isEmpty ? operation : .copy
    }

    /// Image files become `![name](path)` paragraphs at the drop point; anything else is handled normally.
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let images = droppedImageURLs(sender)
        guard !images.isEmpty, isEditable else { return super.performDragOperation(sender) }
        let location = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
        window?.makeFirstResponder(self)
        insertImages(images, at: location, actionName: images.count == 1 ? "Insert Image" : "Insert Images")
        return true
    }

    /// One `![name](path)` paragraph per image file, at `location`, as one undoable edit.
    private func insertImages(_ images: [URL], at location: Int, actionName: String) {
        let images = images.compactMap(keepingTransientImage)
        guard !images.isEmpty else { return }
        let markdown = images.map { ImageSource.markdown(forImageAt: $0, relativeTo: documentURL) }
            .joined(separator: "\n\n") + "\n"
        let end = (markdown as NSString).length - 1
        let edit = MarkdownFormatter.insertBlock(markdown, select: NSRange(location: end, length: 0),
                                                 in: string as NSString, selection: NSRange(location: location, length: 0))
        apply(edit, actionName: actionName)
    }

    /// A file that another app keeps only for a while (a CleanShot capture, a temporary file) is
    /// copied into the document's images folder, so the document doesn't lose it. Other files, and
    /// any file while the document is unsaved, are referenced where they are. Nil if copying failed.
    private func keepingTransientImage(_ file: URL) -> URL? {
        guard let documentURL, ImageSource.isTransient(file) else { return file }
        // Already next to the document (or under its folder): nothing to keep safe.
        let documentFolder = documentURL.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path + "/"
        guard !file.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(documentFolder) else { return file }
        let folder = ImageSource.imagesFolder(for: documentURL)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = ImageSource.copyURL(for: file, in: folder) { FileManager.default.fileExists(atPath: $0.path) }
            try FileManager.default.copyItem(at: file, to: copy)
            return copy
        } catch {
            presentImageError(error)
            return nil
        }
    }

    private func presentImageError(_ error: Error) {
        let alert = NSAlert(error: error)
        if let window { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }

    // MARK: Pasting images

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + [.png, .tiff]
    }

    override func paste(_ sender: Any?) {
        if isEditable, pasteImage(from: .general) { return }
        super.paste(sender)
    }

    /// Image files copied in the Finder are referenced where they are, like dropped ones (or copied,
    /// when temporary). Image data (a screenshot, an image copied in a browser) is saved as a PNG in
    /// the document's `<name>_images` folder, then referenced. Returns false when the pasteboard holds no image, or holds text.
    func pasteImage(from pasteboard: NSPasteboard) -> Bool {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: Self.imageReadingOptions) as? [URL] ?? []
        if !files.isEmpty {
            insertImages(files, at: selectedRange().location, actionName: "Paste Image")
            return true
        }
        guard pasteboard.string(forType: .string) == nil, let data = Self.pngData(from: pasteboard) else { return false }
        guard let documentURL else {
            let alert = NSAlert()
            alert.messageText = "Save the document first"
            alert.informativeText = "eMDi saves pasted images in a folder next to the document, so the document needs a place on disk."
            if let window { alert.beginSheetModal(for: window) } else { alert.runModal() }
            return true
        }
        let folder = ImageSource.imagesFolder(for: documentURL)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = ImageSource.pastedImageURL(in: folder, date: Date()) { FileManager.default.fileExists(atPath: $0.path) }
            try data.write(to: url, options: .withoutOverwriting)
            insertImages([url], at: selectedRange().location, actionName: "Paste Image")
        } catch {
            presentImageError(error)
        }
        return true
    }

    private static func pngData(from pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) { return png }
        guard let tiff = pasteboard.data(forType: .tiff), let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }

    // MARK: Quick Look

    /// The image Quick Look shows, set by a double-click on it.
    private var previewURL: URL?

    /// The file of the loaded image drawn under `point`, if any.
    func imageURL(at point: NSPoint) -> URL? {
        guard let layoutManager = textLayoutManager else { return nil }
        let origin = textContainerOrigin
        guard let fragment = layoutManager.textLayoutFragment(for: CGPoint(x: point.x - origin.x, y: point.y - origin.y))
                as? ImageLayoutFragment,
              let image = fragment.blockImage, image.image != nil, let url = image.url,
              let rect = fragment.imageRect else { return nil }
        let frame = fragment.layoutFragmentFrame
        return rect.offsetBy(dx: frame.minX + origin.x, dy: frame.minY + origin.y).contains(point) ? url : nil
    }

    private func showQuickLook(for url: URL) {
        previewURL = url
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible { panel.reloadData() } else { panel.makeKeyAndOrderFront(nil) }
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { previewURL != nil }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        previewURL = nil
    }

    // MARK: List editing

    override func insertNewline(_ sender: Any?) {
        if !hasMarkedText(), isEditable,
           let edit = TableEditing.newline(in: string as NSString, cells: tableCells, selection: selectedRange()) {
            if edit.replacement.isEmpty && edit.range.length == 0 {
                setSelectedRange(edit.selection)
                scrollRangeToVisible(edit.selection)
            } else {
                apply(edit, actionName: "Add Row")
            }
            return
        }
        if let edit = listEdit(ListEditing.newline) {
            apply(edit, actionName: "Typing")
        } else {
            super.insertNewline(sender)
        }
    }

    /// Table cells (`.tableCell` spans), set by the coordinator after each parse, for Tab navigation.
    var tableCells: [StyleSpan] = []

    /// Tab / Shift-Tab in a table: move between cells (or add a row), never insert a tab character.
    private func moveInTable(backwards: Bool) -> Bool {
        guard !hasMarkedText(), isEditable,
              let edit = TableEditing.tab(in: string as NSString, cells: tableCells, selection: selectedRange(),
                                          backwards: backwards) else { return false }
        if edit.replacement.isEmpty && edit.range.length == 0 {
            setSelectedRange(edit.selection)
            scrollRangeToVisible(edit.selection)
        } else {
            apply(edit, actionName: "Add Row")
        }
        return true
    }

    override func insertTab(_ sender: Any?) {
        if moveInTable(backwards: false) { return }
        if let edit = listEdit(ListEditing.indent) {
            apply(edit, actionName: "Indent")
        } else {
            super.insertTab(sender)
        }
    }

    override func insertBacktab(_ sender: Any?) {
        if moveInTable(backwards: true) { return }
        if let edit = listEdit(ListEditing.outdent) {
            apply(edit, actionName: "Outdent")
        } else {
            super.insertBacktab(sender)
        }
    }

    /// The list edit for the current selection, unless an input method is composing or the caret is in code.
    private func listEdit(_ make: (NSString, NSRange) -> TextEdit?) -> TextEdit? {
        let selection = selectedRange()
        guard !hasMarkedText(), isEditable,
              // `<=` so a caret at the very end of a block (an unclosed fence at the end of the file) counts.
              !codeBlockRanges.contains(where: { selection.location > $0.location && selection.location <= NSMaxRange($0) })
        else { return nil }
        return make(string as NSString, selection)
    }

    // MARK: Formatting commands

    @objc func performFormatCommand(_ sender: Any?) {
        let command: FormatCommand? = switch sender {
        case let item as NSMenuItem: (item.representedObject as? String).flatMap(FormatCommand.init(rawValue:))
        case let sender as FormatCommandSender: sender.command
        default: nil
        }
        guard let command, isEditable else { return }
        apply(command.edit(in: string, selection: selectedRange()), actionName: command.title)
    }

    /// Goes through `shouldChangeText`/`didChangeText` so the edit is undoable and the delegate restyles.
    /// Numbered lists around the edit are then renumbered.
    private func apply(_ edit: TextEdit, actionName: String, scrollsToSelection: Bool = true) {
        isApplyingOwnEdit = true
        defer { isApplyingOwnEdit = false }
        guard shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return }
        textStorage?.replaceCharacters(in: edit.range, with: edit.replacement)
        didChangeText()
        setSelectedRange(edit.selection)
        if scrollsToSelection { scrollRangeToVisible(edit.selection) }
        undoManager?.setActionName(actionName)
        renumberLists(touching: NSRange(location: edit.range.location, length: (edit.replacement as NSString).length))
    }

    // MARK: Renumbering

    /// Set when a change adds or removes a line break, which can add, remove or merge list items.
    private var pendingRenumber: NSRange?
    private var isRenumbering = false

    /// True while emdi applies its own edits (commands, list and table keys), which may restructure tables.
    private var isApplyingOwnEdit = false

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        // Typing, deleting, cutting or pasting must not break a table: keep its `|` and row breaks.
        if !isApplyingOwnEdit, !isRenumbering, !hasMarkedText(), let replacementString,
           undoManager?.isUndoing != true, undoManager?.isRedoing != true,
           let edit = TableEditing.protectingStructure(in: string as NSString, tables: Array(Set(tableCells.map(\.blockRange))),
                                                       range: affectedCharRange, replacement: replacementString) {
            if edit.range.length == 0 && edit.replacement.isEmpty {
                setSelectedRange(edit.selection)
            } else {
                apply(edit, actionName: "Typing")
            }
            return false
        }
        guard super.shouldChangeText(in: affectedCharRange, replacementString: replacementString) else { return false }
        let text = string as NSString
        let removesLineBreak = NSMaxRange(affectedCharRange) <= text.length
            && text.substring(with: affectedCharRange).contains("\n")
        if !isRenumbering, removesLineBreak || replacementString?.contains("\n") == true {
            pendingRenumber = NSRange(location: affectedCharRange.location,
                                      length: ((replacementString ?? "") as NSString).length)
        }
        return true
    }

    override func didChangeText() {
        super.didChangeText()
        if let range = pendingRenumber {
            pendingRenumber = nil
            renumberLists(touching: range)
        }
    }

    /// Keeps numbered lists counting 1, 2, 3… after items are added, removed or moved.
    /// Skipped while undoing or redoing, so undo restores exactly what was there.
    private func renumberLists(touching range: NSRange) {
        guard !isRenumbering, !hasMarkedText(), undoManager?.isUndoing != true, undoManager?.isRedoing != true,
              let edit = ListEditing.renumber(in: string, touching: range, selection: selectedRange()) else { return }
        isRenumbering = true
        defer { isRenumbering = false }
        guard shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return }
        textStorage?.replaceCharacters(in: edit.range, with: edit.replacement)
        didChangeText()
        setSelectedRange(edit.selection)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        var formatItems = FormatCommand.inlineGroup.map(menuItem)
        formatItems.append(.separator())
        formatItems.append(submenuItem("Heading", FormatCommand.headingGroup))
        formatItems += FormatCommand.blockGroup.map(menuItem)
        formatItems.append(submenuItem("Callout", FormatCommand.calloutGroup))
        formatItems.append(submenuItem("Insert", FormatCommand.insertGroup))
        if TableStructure.position(in: string, selection: selectedRange()) != nil {
            formatItems.append(tableSubmenuItem())
        }
        formatItems.append(.separator())
        for (index, item) in formatItems.enumerated() {
            menu.insertItem(item, at: index)
        }
        return menu
    }

    /// Row and column commands, shown only when the caret is in a table.
    private func tableSubmenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Table", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "Table")
        for (index, section) in FormatCommand.tableSections.enumerated() {
            if index > 0 { submenu.addItem(.separator()) }
            section.map(menuItem).forEach(submenu.addItem)
        }
        item.submenu = submenu
        return item
    }

    /// Greys out commands that can't apply here, like deleting the only column of a table.
    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(performFormatCommand(_:)) {
            let command = (menuItem.representedObject as? String).flatMap(FormatCommand.init(rawValue:))
            return isEditable && (command?.isAvailable(in: string, selection: selectedRange()) ?? true)
        }
        return super.validateMenuItem(menuItem)
    }

    private func submenuItem(_ title: String, _ commands: [FormatCommand]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        commands.map(menuItem).forEach(submenu.addItem)
        item.submenu = submenu
        return item
    }

    private func menuItem(_ command: FormatCommand) -> NSMenuItem {
        let item = NSMenuItem(title: command.title, action: #selector(performFormatCommand(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = command.rawValue
        if let symbol = command.symbol {
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        if let shortcut = command.shortcut {
            // Shown for reference; the shortcuts themselves are handled by the Format menu.
            item.keyEquivalent = String(shortcut.key)
            item.keyEquivalentModifierMask = shortcut.modifiers.eventFlags
        }
        return item
    }
}

extension ShortcutModifiers {
    var eventFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.command) { flags.insert(.command) }
        if contains(.option) { flags.insert(.option) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.control) { flags.insert(.control) }
        return flags
    }
}

/// The Copy button of the hovered code block. It draws exactly like the header's own Copy label,
/// over it, in the text color instead of the quieter one, and says "Copied" for a moment after a click.
final class CopyCodeButton: NSButton {
    var fonts = EditorFonts() { didSet { needsDisplay = true } }
    var copied = false {
        didSet {
            // "Copied" is wider than "Copy": grow to the left, keeping the right edge.
            let label = MarkdownTheme.copyLabel(fonts: fonts, copied: copied).size()
            let width = label.height + 4 + label.width + 10
            frame = NSRect(x: frame.maxX - width, y: frame.minY, width: width, height: frame.height)
            needsDisplay = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        title = ""
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        EditorPalette.codeBlockBackground.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        let label = NSMutableAttributedString(attributedString: MarkdownTheme.copyLabel(fonts: fonts, copied: copied))
        label.addAttribute(.foregroundColor, value: EditorPalette.text, range: NSRange(location: 0, length: label.length))
        let size = label.size()
        let width = size.height + 4 + size.width
        // Same place as the drawn label: the frame is that label's rect grown by 5 × 3 points.
        CodeBlockLayoutFragment.drawCopy(label, in: CGRect(x: 5, y: 3, width: width, height: size.height))
    }

    override var isFlipped: Bool { true }
}

/// The button over a table cut at the column's edge: opens the table in full in its own window.
final class ExpandTableButton: NSButton {
    static let side: CGFloat = 22

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        title = ""
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        EditorPalette.background.setFill()
        shape.fill()
        EditorPalette.border.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [EditorPalette.text]))
        guard let symbol = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return }
        let size = symbol.size
        symbol.draw(in: NSRect(x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded(),
                               width: size.width, height: size.height))
    }

    override var isFlipped: Bool { true }
}

extension MarkdownTextView: @preconcurrency QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURL == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewURL as NSURL?
    }
}
