import AppKit
import SwiftUI

/// A borderless window under the menu bar icon, shaped like a system menu.
/// Unlike a menu it stays open (so files can be dragged onto it from Finder) until the icon
/// is clicked again or Escape is pressed.
@MainActor
final class MenuPanel: NSPanel {
    /// Measured from a system NSMenu window on macOS 26.
    static let cornerRadius: CGFloat = 12

    var onClose: (() -> Void)?

    init<Content: View>(rootView: Content) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let background = NSVisualEffectView()
        background.material = .menu
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = Self.cornerRadius
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true

        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        host.frame = background.bounds
        host.autoresizingMask = [.width, .height]
        background.addSubview(host)
        contentView = background

        setContentSize(host.fittingSize)
    }

    override var canBecomeKey: Bool { true }

    /// Escape closes it, like a menu.
    override func cancelOperation(_ sender: Any?) { onClose?() }

    /// Shows the panel with its top-left corner just under `anchor` (the status item's window).
    func show(below anchor: NSWindow?) {
        let size = frame.size
        let screen = anchor?.screen ?? NSScreen.main
        var origin: NSPoint
        if let anchor {
            origin = NSPoint(x: anchor.frame.minX - 4, y: anchor.frame.minY - 1 - size.height)
        } else if let visible = screen?.visibleFrame {
            origin = NSPoint(x: visible.maxX - size.width - 8, y: visible.maxY - 1 - size.height)
        } else {
            origin = .zero
        }
        if let bounds = screen?.frame {
            origin.x = min(max(origin.x, bounds.minX + 4), bounds.maxX - 4 - size.width)
        }
        setFrameOrigin(origin)
        alphaValue = 1
        makeKeyAndOrderFront(nil)
        invalidateShadow()
    }

    func hide() {
        guard isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.alphaValue == 0 else { return }
                self.orderOut(nil)
            }
        })
    }

    /// Follows the SwiftUI content's size, keeping the top edge in place.
    func fit(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != frame.size else { return }
        let top = frame.maxY
        setFrame(NSRect(x: frame.minX, y: top - size.height, width: size.width, height: size.height),
                 display: true)
        invalidateShadow()
    }
}
