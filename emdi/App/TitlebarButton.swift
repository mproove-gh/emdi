import AppKit

/// The small borderless symbol buttons at the right of each document window's title bar
/// (keyboard shortcuts, table of contents, appearance).
@MainActor
enum TitlebarButton {
    static func make(symbol: String, description: String, target: AnyObject?, action: Selector?) -> NSButton {
        let button = NSButton(image: image(symbol, description: description) ?? NSImage(), target: target, action: action)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.contentTintColor = .secondaryLabelColor
        button.translatesAutoresizingMaskIntoConstraints = false
        button.toolTip = description
        return button
    }

    static func image(_ symbol: String, description: String) -> NSImage? {
        NSImage(systemSymbolName: symbol, accessibilityDescription: description)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
    }

    /// A title-bar-sized view with the button centered in it.
    static func container(for button: NSButton) -> NSView {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 36, height: 28))
        container.addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }

    /// Adds `button` at the right of the title bar, once per `id`: returns false when the window already has it.
    /// Each new one goes left of the previous ones.
    @discardableResult
    static func install(_ button: @autoclosure () -> NSButton, id: String, in window: NSWindow) -> Bool {
        let identifier = NSUserInterfaceItemIdentifier(id)
        guard !window.titlebarAccessoryViewControllers.contains(where: { $0.identifier == identifier }) else { return false }
        let controller = NSTitlebarAccessoryViewController()
        controller.identifier = identifier
        controller.view = container(for: button())
        controller.layoutAttribute = .trailing
        window.addTitlebarAccessoryViewController(controller)
        return true
    }
}
