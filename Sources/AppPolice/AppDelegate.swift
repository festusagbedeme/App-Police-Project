import AppKit
import PoliceCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel!
    private var statusBarController: StatusBarController!
    private var preferencesController: PreferencesWindowController?
    private var aboutController: AboutWindowController?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel()
        self.model = model

        let statusBar = StatusBarController(model: model)
        statusBarController = statusBar
        statusBar.openPreferences = { [weak self] in self?.showPreferences() }
        statusBar.openAbout = { [weak self] in self?.showAbout() }
        statusBar.quit = { NSApp.terminate(nil) }

        model.start()
        installSignalHandlers()

        // Optional hooks used by automated UI screenshots.
        let environment = ProcessInfo.processInfo.environment
        if environment["APPOLICE_SHOW_POPOVER"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.statusBarController.showPopover()
            }
        }
        if environment["APPOLICE_OPEN_PREFERENCES"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.showPreferences()
            }
        }
        if environment["APPOLICE_OPEN_ABOUT"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.showAbout()
            }
        }
        if let directory = environment["APPOLICE_SNAPSHOT_DIR"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self else { return }
                SnapshotRenderer.renderAll(model: self.model, to: directory)
                NSApp.terminate(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.shutdown()
        // Never leave throttled processes stopped after AppPolice quits.
        proc_cpulim_suspend_wait()
    }

    private func showPreferences() {
        if preferencesController == nil, let model = model {
            preferencesController = PreferencesWindowController(model: model)
        }
        preferencesController?.present()
    }

    private func showAbout() {
        if aboutController == nil {
            aboutController = AboutWindowController()
        }
        aboutController?.present()
    }

    /// Cleanly release throttled processes when AppPolice receives a
    /// termination signal from the system or a `kill` command.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                proc_cpulim_suspend_wait()
                NSApp.terminate(nil)
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
