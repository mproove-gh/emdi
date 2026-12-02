import AppKit
import SwiftUI

/// emdi ▸ About emdi: the standard panel, with the credit line (`NSHumanReadableCopyright`), a small
/// Alpine Bear picture and the text font's credit, all in the credits area.
@MainActor
enum AboutPanel {
    /// The picture's width in points.
    static let imageWidth: CGFloat = 96
    /// The bundled text font and its author (Inter is under the SIL Open Font License).
    static let fontCredit = "Text set in Inter, by Rasmus Andersson"

    static func show() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: credits(),
            // The credit line is already in the credits, above the picture: don't repeat it at the bottom.
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): "",
        ])
    }

    static func credits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.paragraphSpacing = 8
        let line = Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String ?? ""
        let text = NSMutableAttributedString(string: line + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ])
        if let image = NSImage(named: "AlpineBear") {
            let attachment = NSTextAttachment()
            attachment.image = image
            let height = imageWidth * image.size.height / max(image.size.width, 1)
            attachment.bounds = CGRect(x: 0, y: 0, width: imageWidth, height: height)
            let picture = NSMutableAttributedString(attachment: attachment)
            picture.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: picture.length))
            text.append(picture)
        }
        text.append(NSAttributedString(string: "\n" + fontCredit, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize - 1),
            .foregroundColor: NSColor.tertiaryLabelColor,
            .paragraphStyle: paragraph,
        ]))
        return text
    }
}

/// Replaces emdi ▸ About emdi so the panel shows the picture.
struct AboutCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About emdi") { AboutPanel.show() }
        }
    }
}
