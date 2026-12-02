import SwiftUI

@main
struct EmdiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            DocumentWindow(text: file.$document.text, fileURL: file.fileURL)
        }
        // A new window opens as a tall page centered on the screen, not the system's small landscape default.
        .defaultWindowPlacement { _, context in
            let withContents = UserDefaults.standard.bool(forKey: DocumentOutline.defaultsKey)
            return WindowPlacement(.center, size: DocumentWindowSize.size(for: context.defaultDisplay.visibleRect.size,
                                                                         withContents: withContents))
        }
        .commands {
            AboutCommands()
            FormatCommands()
            OutlineCommands()
            HelpCommands()
        }

        Settings {
            SettingsView()
        }
    }
}
