import AppKit
import PeelKit
import UserNotifications

/// Posts one notification per batch. Clicking it shows the new files in Finder.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private nonisolated static let outputsKey = "outputs"

    override init() {
        super.init()
        center.delegate = self
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert]) { _, _ in }
    }

    func announce(_ jobs: [ConversionJob]) {
        let done = jobs.filter { $0.state == .done }
        let failed = jobs.compactMap { job -> (ConversionJob, String)? in
            if case .failed(let message) = job.state { return (job, message) }
            return nil
        }
        guard !done.isEmpty || !failed.isEmpty else { return }  // Only cancelled or skipped.

        let content = UNMutableNotificationContent()
        switch (done.count, failed.count) {
        case (1, 0):
            content.title = "Converted"
            content.body = done[0].output?.lastPathComponent ?? ""
        case (_, 0):
            content.title = "Converted \(done.count) files"
        case (0, 1):
            content.title = "Couldn't convert"
            content.body = "\(failed[0].0.input.lastPathComponent): \(failed[0].1)"
        default:
            content.title = done.isEmpty ? "Couldn't convert \(failed.count) files"
                                         : "\(done.count) converted, \(failed.count) failed"
            content.body = failed.map { "\($0.0.input.lastPathComponent): \($0.1)" }.joined(separator: "\n")
        }
        content.userInfo = [Self.outputsKey: done.compactMap { $0.output?.path }]
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let paths = response.notification.request.content.userInfo[Self.outputsKey] as? [String] ?? []
        await MainActor.run {
            let urls = paths.map { URL(fileURLWithPath: $0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
            if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
        }
    }
}
