import AppKit
import SwiftUI

/// Hosts the SwiftUI preferences form in a standard AppKit window.
final class PreferencesWindowController: NSWindowController {
    init(model: AppModel) {
        let hosting = NSHostingController(rootView: PreferencesView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "AppPolice Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        guard let window = window else { return }
        if !window.isVisible {
            window.center()
        }
        showWindow(nil)
        AppActivation.bringToFront(window)
    }
}

/// Hosts the SwiftUI about panel in a standard AppKit window.
final class AboutWindowController: NSWindowController {
    init() {
        let hosting = NSHostingController(rootView: AboutView())
        let window = NSWindow(contentViewController: hosting)
        window.title = "About AppPolice"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        guard let window = window else { return }
        if !window.isVisible {
            window.center()
        }
        showWindow(nil)
        AppActivation.bringToFront(window)
    }
}
