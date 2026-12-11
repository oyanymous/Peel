import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var statusItem: StatusItemController?
    private lazy var services = ServiceProvider(model: model)

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Set before launch finishes, so a service request that launched Peel is not missed.
        NSApp.servicesProvider = services
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController(model: model)
        #if DEBUG
        // `open Peel.app --args -PeelShowPopover YES` opens the popover at launch, for screenshots.
        if UserDefaults.standard.bool(forKey: "PeelShowPopover") {
            // After a moment: the menu bar places the icon after launch finishes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                MainActor.assumeIsolated { self?.statusItem?.showPopover() }
            }
        }
        // `-PeelShowSettings YES` opens the settings window at launch.
        if UserDefaults.standard.bool(forKey: "PeelShowSettings") {
            statusItem?.settings.show()
        }
        // `-PeelSnapshotDir /path` saves the popover as a PNG every second, for checking the design.
        if let dir = UserDefaults.standard.string(forKey: "PeelSnapshotDir") {
            var count = 0
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    count += 1
                    self?.statusItem?.snapshot(to: URL(fileURLWithPath: dir), name: "t\(count)")
                }
            }
        }
        #endif
    }

    /// Opening Peel.app while it runs shows the popover, or Settings when macOS hides the menu bar icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard let statusItem else { return false }
        if statusItem.isIconVisible {
            statusItem.showPopover()
        } else {
            statusItem.settings.show()
        }
        return false
    }

    /// Stops running conversions first, so no ffmpeg keeps running and no partial file is left behind.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.hasActiveJobs else { return .terminateNow }
        Task {
            await model.cancelAllAndWait()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Files from Finder's "Open With", from dropping on the app, and from the Quick Action extension.
    func application(_ application: NSApplication, open urls: [URL]) {
        model.convert(urls)
    }
}

MainActor.assumeIsolated {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.run()
}
