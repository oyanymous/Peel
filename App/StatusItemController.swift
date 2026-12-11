import AppKit
import Observation
import SwiftUI

/// The menu bar icon: click to show or hide the Peel window, drop files on it to convert them.
@MainActor
final class StatusItemController: NSObject, NSWindowDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var panel: MenuPanel!
    private let model: AppModel
    let settings: SettingsWindowController

    init(model: AppModel) {
        self.model = model
        self.settings = SettingsWindowController(model: model)
        super.init()

        if let button = statusItem.button {
            button.image = MenuBarIcon.image(progress: nil)
            button.target = self
            button.action = #selector(togglePopover)
            button.setAccessibilityLabel("Peel")
            // The status bar window forwards drag events to its delegate.
            button.window?.registerForDraggedTypes([.fileURL])
            button.window?.delegate = self
        }

        let menu = MenuView(openSettings: { [weak self] in
            self?.settings.show()
        })
        .environment(model)
        .fixedSize()
        .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] size in
            self?.panel?.fit(size)
        }
        panel = MenuPanel(rootView: menu)
        panel.onClose = { [weak self] in self?.panel.hide() }

        observeProgress()
    }

    @objc private func togglePopover() {
        if panel.isVisible && panel.alphaValue > 0 {
            panel.hide()
        } else {
            showPopover()
        }
    }

    /// False when macOS hides the icon: a crowded menu bar behind the notch, or turned off in System Settings.
    var isIconVisible: Bool {
        guard let window = statusItem.button?.window, statusItem.isVisible else { return false }
        return window.occlusionState.contains(.visible)
            && NSScreen.screens.contains { $0.frame.intersects(window.frame) }
    }

    func showPopover() {
        panel.show(below: statusItem.button?.window)
    }

    #if DEBUG
    /// Saves the window and the menu bar icon as PNGs (for checking the design without screen recording).
    func snapshot(to folder: URL, name: String) {
        guard let view = panel.contentView else { return }
        func save(_ rep: NSBitmapImageRep?, _ file: String) {
            guard let data = rep?.representation(using: .png, properties: [:]) else { return }
            try? data.write(to: folder.appendingPathComponent(file))
        }
        // Draw on the window background colour, which the view itself does not paint.
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        if let rep {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.windowBackgroundColor.setFill()
            view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        save(rep, "\(name)-popover.png")
        settings.snapshot(to: folder.appendingPathComponent("\(name)-settings.png"))
        if let icon = statusItem.button?.image, let tiff = icon.tiffRepresentation {
            save(NSBitmapImageRep(data: tiff), "\(name)-icon.png")
        }
    }
    #endif

    /// Redraws the icon whenever overall progress changes.
    private func observeProgress() {
        let progress = withObservationTracking {
            model.overallProgress
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeProgress() }
        }
        statusItem.button?.image = MenuBarIcon.image(progress: progress)
    }

    // MARK: Dropping files on the icon

    private func fileURLs(from info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    @objc func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !AppModel.convertibleFiles(in: fileURLs(from: sender)).isEmpty else { return [] }
        statusItem.button?.highlight(true)
        return .copy
    }

    @objc func draggingExited(_ sender: NSDraggingInfo?) {
        statusItem.button?.highlight(false)
    }

    @objc func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        statusItem.button?.highlight(false)
        let urls = fileURLs(from: sender)
        guard !AppModel.convertibleFiles(in: urls).isEmpty else { return false }
        model.convert(urls)
        return true
    }
}

enum MenuBarIcon {
    /// The waveform symbol, or while converting, a smaller one inside a progress ring.
    static func image(progress: Double?) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let symbolSize: CGFloat = progress == nil ? 14 : 8
            if let progress {
                let center = NSPoint(x: rect.midX, y: rect.midY)
                let radius = rect.width / 2 - 1.5
                let track = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
                track.lineWidth = 1.5
                NSColor.black.withAlphaComponent(0.25).setStroke()
                track.stroke()

                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                              endAngle: 90 - 360 * max(0.02, progress), clockwise: true)
                arc.lineWidth = 1.5
                arc.lineCapStyle = .round
                NSColor.black.setStroke()
                arc.stroke()
            }
            let config = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
            if let symbol = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let origin = NSPoint(x: rect.midX - symbol.size.width / 2, y: rect.midY - symbol.size.height / 2)
                symbol.draw(in: NSRect(origin: origin, size: symbol.size))
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = progress.map { "Peel, converting, \(Int($0 * 100)) percent" } ?? "Peel"
        return image
    }
}
