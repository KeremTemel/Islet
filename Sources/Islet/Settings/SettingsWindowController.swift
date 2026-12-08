import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
    }

    func show(section: SettingsSection? = nil) {
        if window == nil || section != nil {
            let root = SettingsView(model: model, selection: section ?? .general)
            if let window {
                window.contentViewController = NSHostingController(rootView: root)
            } else {
                let controller = NSHostingController(rootView: root)
                let window = NSWindow(contentViewController: controller)
                window.title = "Islet Ayarları"
                window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
                window.toolbarStyle = .unified
                window.setContentSize(NSSize(width: 760, height: 560))
                window.isReleasedWhenClosed = false
                window.delegate = self
                window.center()
                self.window = window
            }
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func snapshotPNG() -> Data? {
        guard let view = window?.contentView, window?.isVisible == true else { return nil }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    func windowWillClose(_ notification: Notification) {
        // Back to a menu-bar-only app once settings close.
        NSApp.setActivationPolicy(.accessory)
    }
}
