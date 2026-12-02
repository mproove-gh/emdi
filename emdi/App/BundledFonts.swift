import CoreText
import Foundation

/// The fonts emdi ships with (Inter, in `Resources/Fonts`), registered for emdi only: nothing is
/// installed on the Mac, and other apps don't see them.
enum BundledFonts {
    static let files = ["InterVariable.ttf", "InterVariable-Italic.ttf"]

    /// Registers the bundled fonts. Call before the first document opens. Returns the files that failed.
    @discardableResult
    static func register(from bundle: Bundle = .main) -> [String] {
        files.filter { name in
            guard let url = bundle.url(forResource: name, withExtension: nil) else { return true }
            var error: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) { return false }
            // Already registered (a second call) is fine.
            let code = error.map { CFErrorGetCode($0.takeRetainedValue()) } ?? 0
            return code != CTFontManagerError.alreadyRegistered.rawValue
        }
    }
}
