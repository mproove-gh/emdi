import AppKit
import Observation
import SwiftUI

/// The table of contents of one document window: its headings, whether the panel is open, and how to
/// reach a heading. The editor fills `entries` after each parse and sets `reveal`.
@MainActor @Observable
final class DocumentOutline {
    static let defaultsKey = "showTableOfContents"

    var entries: [OutlineEntry] = []
    /// Whether the panel is open. New windows open it as the last one was left.
    var isShown: Bool {
        didSet { defaults.set(isShown, forKey: Self.defaultsKey) }
    }
    /// Moves the caret to a heading and scrolls it to the top of the editor. Set by the editor.
    @ObservationIgnored var reveal: ((OutlineEntry) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isShown = defaults.bool(forKey: Self.defaultsKey)
    }
}

/// A document window: the editor, with the table of contents in an inspector panel on the right.
struct DocumentWindow: View {
    @Binding var text: String
    var fileURL: URL?
    @State private var outline = DocumentOutline()

    var body: some View {
        MarkdownEditorView(text: $text, fileURL: fileURL, outline: outline)
            .frame(minWidth: 480, minHeight: 360)
            .inspector(isPresented: $outline.isShown) {
                OutlinePanel(outline: outline)
                    .inspectorColumnWidth(min: 180, ideal: 240, max: 420)
            }
            .background(DocumentTabsHook(outline: outline))
            .focusedSceneValue(\.documentOutline, outline)
    }
}

/// The list of headings, indented by level, on a shade deeper than the page. A click scrolls the
/// editor to the heading.
struct OutlinePanel: View {
    let outline: DocumentOutline
    @State private var hovered: Int?

    var body: some View {
        let top = outline.entries.map(\.level).min() ?? 1
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                Text("CONTENTS")
                    .font(.caption.weight(.semibold))
                    .tracking(1.2)
                    .foregroundStyle(Color(nsColor: EditorPalette.secondaryText))
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                ForEach(outline.entries) { entry in
                    row(entry, depth: entry.level - top)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 14)
        }
        .overlay {
            if outline.entries.isEmpty {
                Text("No headings")
                    .foregroundStyle(Color(nsColor: EditorPalette.secondaryText))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: EditorPalette.panelBackground))
    }

    private func row(_ entry: OutlineEntry, depth: Int) -> some View {
        Button {
            outline.reveal?(entry)
        } label: {
            Text(entry.title)
                .font(depth == 0 ? .body.weight(.semibold) : .body)
                .foregroundStyle(Color(nsColor: depth < 2 ? EditorPalette.text : EditorPalette.secondaryText))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, CGFloat(depth) * 14)
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(hovered == entry.id ? Color(nsColor: EditorPalette.background) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(entry.title)
        .onHover { inside in
            if inside { hovered = entry.id } else if hovered == entry.id { hovered = nil }
        }
    }
}

extension FocusedValues {
    /// The table of contents of the key document window, for the View menu.
    @Entry var documentOutline: DocumentOutline?
}

/// View ▸ Show/Hide Table of Contents (⌥⌘0), for the key document window.
struct OutlineCommands: Commands {
    @FocusedValue(\.documentOutline) private var outline

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button(outline?.isShown == true ? "Hide Table of Contents" : "Show Table of Contents") {
                outline?.isShown.toggle()
            }
            .keyboardShortcut("0", modifiers: [.command, .option])
            .disabled(outline == nil)
            Divider()
        }
    }
}

/// The title bar button that opens and closes the window's table of contents.
@MainActor
final class OutlineToggle: NSTitlebarAccessoryViewController {
    private static let id = NSUserInterfaceItemIdentifier("emdi.outlineToggle")
    private weak var outline: DocumentOutline?
    private let button = NSButton(image: NSImage(), target: nil, action: nil)

    static func install(in window: NSWindow, outline: DocumentOutline) {
        guard !window.titlebarAccessoryViewControllers.contains(where: { $0.identifier == id }) else { return }
        window.addTitlebarAccessoryViewController(OutlineToggle(outline: outline))
    }

    private init(outline: DocumentOutline) {
        self.outline = outline
        super.init(nibName: nil, bundle: nil)
        identifier = Self.id
        layoutAttribute = .trailing
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        button.target = self
        button.action = #selector(toggle)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: "Table of Contents")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
        button.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 36, height: 28))
        container.addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        view = container
        update()
    }

    @objc private func toggle() {
        outline?.isShown.toggle()
    }

    /// Shows whether the panel is open, and follows it however it is toggled (button, menu, shortcut).
    private func update() {
        let shown = withObservationTracking {
            outline?.isShown ?? false
        } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
        button.contentTintColor = shown ? .labelColor : .secondaryLabelColor
        button.toolTip = shown ? "Hide Table of Contents (⌥⌘0)" : "Show Table of Contents (⌥⌘0)"
    }
}
