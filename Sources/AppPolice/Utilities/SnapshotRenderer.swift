import AppKit
import SwiftUI

/// Development helper: renders the main SwiftUI surfaces straight to PNG
/// files, independent of the display or screen-recording permissions. It is
/// only used when `APPOLICE_SNAPSHOT_DIR` is set and is inert otherwise.
@MainActor
enum SnapshotRenderer {
    static func renderAll(model: AppModel, to directory: String) {
        let base = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        let light = NSAppearance(named: .aqua)
        let dark = NSAppearance(named: .darkAqua)

        let dashboard = DashboardView(
            model: model,
            onOpenPreferences: {},
            onOpenAbout: {},
            onQuit: {},
            onClose: {}
        )
        model.startMonitoring()
        render(
            dashboard,
            size: CGSize(width: Theme.popoverWidth, height: Theme.popoverHeight),
            appearance: light,
            to: base.appendingPathComponent("dashboard.png")
        )
        render(
            dashboard,
            size: CGSize(width: Theme.popoverWidth, height: Theme.popoverHeight),
            appearance: dark,
            to: base.appendingPathComponent("dashboard-dark.png")
        )
        model.stopMonitoring()

        let tabs: [(String, String)] = [
            ("general", "settings-general.png"),
            ("battery", "settings-battery.png"),
            ("keepawake", "settings-keepawake.png"),
            ("limiter", "settings-limiter.png")
        ]
        for (tab, file) in tabs {
            setenv("APPOLICE_DEBUG_PREFS_TAB", tab, 1)
            let view = PreferencesView(model: model)
            render(
                view,
                size: CGSize(width: 540, height: 660),
                appearance: light,
                to: base.appendingPathComponent(file)
            )
        }
        setenv("APPOLICE_DEBUG_PREFS_TAB", "battery", 1)
        render(
            PreferencesView(model: model),
            size: CGSize(width: 540, height: 660),
            appearance: dark,
            to: base.appendingPathComponent("settings-battery-dark.png")
        )
        unsetenv("APPOLICE_DEBUG_PREFS_TAB")

        render(
            AboutView(),
            size: CGSize(width: 410, height: 446),
            appearance: light,
            to: base.appendingPathComponent("about.png")
        )
        print("Snapshots written to \(base.path)")
    }

    static func render<V: View>(
        _ view: V,
        size: CGSize,
        appearance: NSAppearance?,
        to url: URL
    ) {
        let wrapped = ZStack {
            Color(nsColor: .windowBackgroundColor)
            view
        }
        .frame(width: size.width, height: size.height)

        let host = NSHostingView(rootView: wrapped)
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = appearance
        host.wantsLayer = true

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.backgroundColor = .windowBackgroundColor
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderBack(nil)

        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            window.orderOut(nil)
            return
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
        window.orderOut(nil)
    }
}
