import AppKit

/// Handles the "Extract Audio with Peel" service declared in Info.plist (`NSServices`).
///
/// A second route from Finder besides the Quick Action extension. macOS launches Peel
/// if it is not running, then calls `extractAudio(_:userData:error:)` with the selected files.
@MainActor
final class ServiceProvider: NSObject {
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
    }

    @objc func extractAudio(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        let urls = pasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = "No files were selected." as NSString
            return
        }
        model.convert(urls)
    }
}
