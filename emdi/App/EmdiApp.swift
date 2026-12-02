import SwiftUI

@main
struct EmdiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            DocumentWindow(text: file.$document.text, fileURL: file.fileURL)
        }
        .commands {
            FormatCommands()
            OutlineCommands()
            HelpCommands()
        }

        Settings {
            SettingsView()
        }
    }
}
