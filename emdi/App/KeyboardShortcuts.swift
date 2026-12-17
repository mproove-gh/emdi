import AppKit
import SwiftUI

extension Shortcut {
    /// View ▸ Show Table of Contents.
    static let tableOfContents = Shortcut(key: "0", modifiers: [.command, .option])
    /// Help ▸ Keyboard Shortcuts.
    static let keyboardShortcuts = Shortcut(key: "/", modifiers: .command)

    /// The shortcut as macOS writes it in menus: ⌃⌥⇧⌘ then the key.
    var symbols: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + String(key).uppercased()
    }
}

/// Every keyboard shortcut and key or mouse gesture emdi defines, grouped for the Keyboard Shortcuts window.
/// The Format commands come from `FormatCommand`, so a new command with a shortcut shows up by itself.
enum KeyboardShortcutList {
    struct Item: Hashable {
        var title: String
        var keys: String
    }

    struct Section: Hashable {
        var title: String
        var items: [Item]
    }

    static var sections: [Section] {
        func commands(_ title: String, _ list: [FormatCommand]) -> Section {
            Section(title: title, items: list.compactMap { command in
                command.shortcut.map { Item(title: command.title, keys: $0.symbols) }
            })
        }
        return [
            commands("Text", FormatCommand.inlineGroup),
            commands("Headings", FormatCommand.headingGroup),
            commands("Blocks", FormatCommand.blockGroup),
            Section(title: "Lists, Quotes and Tables", items: [
                Item(title: "Continue the list or quote", keys: "↩"),
                Item(title: "End the list (on an empty item)", keys: "↩"),
                Item(title: "Indent list items", keys: "⇥"),
                Item(title: "Unindent list items", keys: "⇧⇥"),
                Item(title: "Remove a checkbox or a quote level", keys: "⌫"),
                Item(title: "Next table cell (adds a row at the end)", keys: "⇥"),
                Item(title: "Previous table cell", keys: "⇧⇥"),
                Item(title: "Cell below (adds a row at the end)", keys: "↩"),
            ]),
            Section(title: "Mouse", items: [
                Item(title: "Open a link", keys: "⌘ Click"),
                Item(title: "Tick a task", keys: "Click the box"),
                Item(title: "Preview an image in Quick Look", keys: "Double-click"),
                Item(title: "Show a clipped table in full", keys: "Click ⤡"),
                Item(title: "Insert images", keys: "Drop or ⌘V"),
            ]),
            Section(title: "Window", items: [
                Item(title: "Show or Hide Table of Contents", keys: Shortcut.tableOfContents.symbols),
                Item(title: "Keyboard Shortcuts", keys: Shortcut.keyboardShortcuts.symbols),
                Item(title: "Find", keys: "⌘F"),
                Item(title: "Settings", keys: "⌘,"),
            ]),
            Section(title: "Documents", items: [
                Item(title: "New", keys: "⌘N"),
                Item(title: "Open", keys: "⌘O"),
                Item(title: "Save", keys: "⌘S"),
                Item(title: "Close", keys: "⌘W"),
                Item(title: "Undo", keys: "⌘Z"),
                Item(title: "Redo", keys: "⇧⌘Z"),
            ]),
        ]
    }
}

/// The Keyboard Shortcuts window: the sections in two columns, on the editor's paper.
struct KeyboardShortcutsView: View {
    var body: some View {
        let sections = KeyboardShortcutList.sections
        let split = 3  // Text, Headings, Blocks on the left; the rest on the right.
        ScrollView {
            HStack(alignment: .top, spacing: 36) {
                column(Array(sections.prefix(split)))
                column(Array(sections.dropFirst(split)))
            }
            .padding(28)
        }
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: EditorPalette.background))
        .frame(minWidth: 680, minHeight: 420)
    }

    private func column(_ sections: [KeyboardShortcutList.Section]) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(sections, id: \.self) { section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title.uppercased())
                        .font(.caption.weight(.semibold))
                        .tracking(1.2)
                        .foregroundStyle(Color(nsColor: EditorPalette.secondaryText))
                        .padding(.bottom, 2)
                    ForEach(section.items, id: \.self) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(item.title)
                                .foregroundStyle(Color(nsColor: EditorPalette.text))
                            Spacer(minLength: 8)
                            Text(item.keys)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Color(nsColor: EditorPalette.text))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5)
                                    .fill(Color(nsColor: EditorPalette.panelBackground)))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// Opens the single Keyboard Shortcuts window, from the title bar button or Help ▸ Keyboard Shortcuts.
@MainActor
final class KeyboardShortcutsWindow: NSObject {
    static let shared = KeyboardShortcutsWindow()
    private var window: NSWindow?

    @objc func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: KeyboardShortcutsView()))
            window.title = "Keyboard Shortcuts"
            window.styleMask = [.titled, .closable, .resizable]
            window.tabbingMode = .disallowed
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 760, height: 620))
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Help ▸ Keyboard Shortcuts (⌘/), in place of the app's missing help book.
struct HelpCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { KeyboardShortcutsWindow.shared.show() }
                .keyboardShortcut(KeyEquivalent(Shortcut.keyboardShortcuts.key),
                                  modifiers: Shortcut.keyboardShortcuts.modifiers.eventModifiers)
        }
    }
}
