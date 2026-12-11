import AppKit
import os
import UniformTypeIdentifiers

private let log = Logger(subsystem: "app.peel.Peel.ExtractAudio", category: "QuickAction")

/// Finder's "Extract Audio" Quick Action.
///
/// It converts nothing itself: extensions must be sandboxed, and running ffmpeg on the
/// user's files from a sandbox is fragile. It opens the selected videos in Peel instead,
/// which converts them with the saved settings. Peel is launched in the background if needed.
final class ActionRequestHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let providers = (context.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let collector = URLCollector()
        let group = DispatchGroup()

        for provider in providers {
            guard let type = Self.loadableType(of: provider) else { continue }
            group.enter()
            provider.loadItem(forTypeIdentifier: type) { item, error in
                if let url = item as? URL {
                    collector.add(url)
                } else if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil),
                          url.isFileURL, FileManager.default.fileExists(atPath: url.path) {
                    // A file URL sent as bytes. (Not the movie's own bytes: those fail the checks above.)
                    collector.add(url)
                } else {
                    log.error("Could not read a selected item: \(String(describing: error), privacy: .public)")
                }
                group.leave()
            }
        }

        nonisolated(unsafe) let context = context
        group.notify(queue: .main) {
            MainActor.assumeIsolated {
                Self.openInPeel(collector.urls) {
                    context.completeRequest(returningItems: nil)
                }
            }
        }
    }

    /// A movie type the provider offers, else a plain file URL.
    private static func loadableType(of provider: NSItemProvider) -> String? {
        provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .movie) == true }
            ?? (provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) ? UTType.fileURL.identifier : nil)
    }

    @MainActor
    private static func openInPeel(_ urls: [URL], completion: @escaping @Sendable () -> Void) {
        guard !urls.isEmpty else { return completion() }
        // ExtractAudio.appex → PlugIns → Contents → Peel.app
        let peel = Bundle.main.bundleURL
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.open(urls, withApplicationAt: peel, configuration: configuration) { _, error in
            if let error {
                log.error("Could not open files in Peel: \(error.localizedDescription, privacy: .public)")
            } else {
                log.info("Sent \(urls.count) file(s) to Peel")
            }
            completion()
        }
    }
}

/// Collects URLs from item provider callbacks, which arrive on arbitrary threads.
private final class URLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var collected: [URL] = []

    func add(_ url: URL) {
        lock.withLock { collected.append(url) }
    }

    /// Sorted by name, since callbacks arrive in any order.
    var urls: [URL] {
        lock.withLock { collected.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending } }
    }
}
