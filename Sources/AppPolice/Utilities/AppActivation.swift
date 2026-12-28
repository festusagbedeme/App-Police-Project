import AppKit

enum AppActivation {
    /// Bring this accessory (menu bar) app to the front reliably on both
    /// older and newer macOS releases.
    static func activate() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Activate the app and bring a specific window to the front.
    static func bringToFront(_ window: NSWindow) {
        activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}
