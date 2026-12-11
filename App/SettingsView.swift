import AppKit
import PeelKit
import SwiftUI

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var login = LaunchAtLogin()

    var body: some View {
        @Bindable var model = model
        Form {
            LabeledContent("Startup:") {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Launch Peel at login", isOn: Binding(get: { login.isEnabled }, set: { login.set($0) }))
                    if login.needsApproval {
                        Button("Allow in System Settings…") { login.openSystemSettings() }
                            .buttonStyle(.link)
                            .font(.callout)
                    }
                    if let error = login.error {
                        Text(error).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.bottom, 8)

            Picker("Save to:", selection: Binding(
                get: { model.outputFolder == nil ? 0 : 1 },
                set: { tag in
                    if tag == 0 { model.outputFolder = nil }
                    if tag == 2 { chooseFolder() }
                }
            )) {
                Text("Same folder as video").tag(0)
                if let folder = model.outputFolder {
                    Text(folder.lastPathComponent).tag(1)
                }
                Divider()
                Text("Choose folder…").tag(2)
            }
            .help(model.outputFolder?.path ?? "Next to each video")
            Picker("If the file exists:", selection: $model.conflictPolicy) {
                Text("Add a number").tag(ConflictPolicy.addNumber)
                Text("Replace it").tag(ConflictPolicy.replace)
                Text("Skip").tag(ConflictPolicy.skip)
            }
            Toggle("Show a notification when done", isOn: $model.notifyWhenDone)
        }
        .padding(20)
        // The login item can be changed in System Settings while this window is open.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            login.refresh()
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            model.outputFolder = url
        }
    }
}

struct FormatSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Picker("Format:", selection: $model.format) {
                ForEach(AudioFormat.allCases) { Text($0.displayName).tag($0) }
            }
            Picker("Quality:", selection: $model.quality) {
                ForEach(Quality.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(model.format == .original || model.format == .alac)
            Toggle("Keep title, artist and cover art", isOn: $model.keepMetadata)
            Text(caption)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
    }

    private var caption: String {
        switch model.format {
        case .original: "Copies the audio track as it is. Fastest, with no quality loss."
        case _ where model.format.isLossless: "Lossless: the audio is not changed."
        default: "Good is right for almost everything."
        }
    }
}

/// Owns the settings window, so it can be opened from the popover.
@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            tabs.addTabViewItem(tab("General", symbol: "gearshape", GeneralSettings()))
            tabs.addTabViewItem(tab("Format", symbol: "waveform", FormatSettings()))
            #if DEBUG
            // `-PeelSettingsTab 1` opens on the Format tab, for snapshots.
            tabs.selectedTabViewItemIndex = UserDefaults.standard.integer(forKey: "PeelSettingsTab")
            #endif
            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable]
            window.toolbarStyle = .preference
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// One toolbar tab; the window takes each tab's height as it is shown.
    private func tab(_ label: String, symbol: String, _ view: some View) -> NSTabViewItem {
        let host = NSHostingController(rootView: view.frame(width: 420).fixedSize().environment(model))
        host.sizingOptions = .preferredContentSize
        // The tab view controller shows the selected tab's title as the window title.
        host.title = label
        let item = NSTabViewItem(viewController: host)
        item.label = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        return item
    }

    #if DEBUG
    /// Saves the window's content as a PNG (no screen recording permission needed).
    func snapshot(to url: URL) {
        guard let view = window?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.windowBackgroundColor.setFill()
        view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
    #endif
}
