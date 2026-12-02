import Testing
@testable import emdi

struct KeyboardShortcutListTests {
    @Test func writesShortcutsLikeMenus() {
        #expect(Shortcut(key: "b", modifiers: .command).symbols == "⌘B")
        #expect(Shortcut(key: "x", modifiers: [.command, .shift]).symbols == "⇧⌘X")
        #expect(Shortcut(key: "q", modifiers: [.command, .option]).symbols == "⌥⌘Q")
        #expect(Shortcut(key: "`", modifiers: .control).symbols == "⌃`")
    }

    @Test func listsEveryFormatShortcut() {
        let items = KeyboardShortcutList.sections.flatMap(\.items)
        for command in FormatCommand.allCases {
            guard let shortcut = command.shortcut else { continue }
            #expect(items.contains(.init(title: command.title, keys: shortcut.symbols)), "\(command)")
        }
        #expect(items.contains { $0.keys == Shortcut.tableOfContents.symbols })
        #expect(items.contains { $0.keys == Shortcut.keyboardShortcuts.symbols })
    }

    @Test func noShortcutIsUsedTwice() {
        let keys = FormatCommand.allCases.compactMap(\.shortcut?.symbols)
            + [Shortcut.tableOfContents.symbols, Shortcut.keyboardShortcuts.symbols]
        #expect(Set(keys).count == keys.count)
    }
}
