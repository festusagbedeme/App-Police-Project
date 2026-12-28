import AppKit
import Combine
import SwiftUI

/// Owns the menu bar status item, its popover dashboard and right-click menu.
final class StatusBarController: NSObject, NSPopoverDelegate, NSMenuDelegate {
    private let model: AppModel
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var cancellables = Set<AnyCancellable>()

    var openPreferences: (() -> Void)?
    var openAbout: (() -> Void)?
    var quit: (() -> Void)?

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        popover = NSPopover()
        super.init()

        let root = DashboardView(
            model: model,
            onOpenPreferences: { [weak self] in
                self?.closePopover()
                self?.openPreferences?()
            },
            onOpenAbout: { [weak self] in
                self?.closePopover()
                self?.openAbout?()
            },
            onQuit: { [weak self] in
                self?.closePopover()
                NSApp.terminate(nil)
            },
            onClose: { [weak self] in
                self?.closePopover()
            }
        )
        popover.contentViewController = NSHostingController(rootView: root)
        popover.contentSize = NSSize(width: Theme.popoverWidth, height: Theme.popoverHeight)
        // `.transient` closes the popover when the user clicks elsewhere.
        // A sticky variant is available through a debug environment variable
        // so automated screenshots are not dismissed by other windows.
        popover.behavior = ProcessInfo.processInfo.environment["APPOLICE_STICKY_POPOVER"] == "1" ? .applicationDefined : .transient
        popover.animates = true
        popover.delegate = self

        if let button = statusItem.button {
            button.image = Self.statusImage()
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "AppPolice — CPU limiter"
            button.setAccessibilityLabel("AppPolice")
        }

        model.$allLimitsPaused
            .combineLatest(model.$activeLimits)
            .receive(on: RunLoop.main)
            .sink { [weak self] value in
                self?.updateStatusIcon(paused: value.0, hasActiveLimits: !value.1.isEmpty)
            }
            .store(in: &cancellables)

        model.$showBatteryInMenuBar
            .combineLatest(model.$batteryPercent, model.$isOnBattery, model.$isCharging)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusTitle()
            }
            .store(in: &cancellables)

        model.$keepAwakeMode
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusTooltip()
            }
            .store(in: &cancellables)
    }

    // MARK: - Status icon

    /// The original AppPolice shield-and-lines menu bar icon, rendered as a
    /// template so macOS tints it correctly in light and dark menu bars.
    private static func statusImage() -> NSImage {
        if let image = NSImage(named: "status_icon")
            ?? Bundle.main.url(forResource: "status_icon", withExtension: "png").flatMap({ NSImage(contentsOf: $0) }) {
            image.size = NSSize(width: 22, height: 18)
            image.isTemplate = true
            return image
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        if let fallback = NSImage(systemSymbolName: "shield", accessibilityDescription: "AppPolice")?
            .withSymbolConfiguration(configuration) {
            fallback.isTemplate = true
            return fallback
        }
        return NSImage(size: NSSize(width: 22, height: 18))
    }

    private func updateStatusIcon(paused: Bool, hasActiveLimits: Bool) {
        statusItem.button?.image = Self.statusImage()
        // Keep the classic shield icon; dim it while every limit is paused.
        statusItem.button?.appearsDisabled = paused
        updateStatusTooltip()
    }

    /// Optionally shows the battery percentage next to the shield, like the
    /// battery readout in Mac 4 Breakfast's menu bar.
    private func updateStatusTitle() {
        guard let button = statusItem.button else { return }
        if model.showBatteryInMenuBar, let percent = model.batteryPercent {
            statusItem.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            button.title = " \(percent)%"
        } else {
            statusItem.length = NSStatusItem.squareLength
            button.imagePosition = .imageOnly
            button.title = ""
        }
        updateStatusTooltip()
    }

    private func updateStatusTooltip() {
        var summary: String
        if model.allLimitsPaused {
            summary = "AppPolice — limits paused"
        } else if !model.activeLimits.isEmpty {
            summary = "AppPolice — \(model.activeLimits.count) limit(s) active"
        } else {
            summary = "AppPolice — CPU limiter"
        }
        if model.keepAwakeMode != .off {
            summary += " · Keep Awake: \(model.keepAwakeMode.title)"
        }
        if let percent = model.batteryPercent {
            let state = model.isCharging ? "charging" : (model.isOnBattery ? "on battery" : "plugged in")
            summary += " · \(percent)% \(state)"
        }
        statusItem.button?.toolTip = summary
    }

    // MARK: - Click handling

    @objc private func statusItemClicked(_ sender: Any?) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        AppActivation.activate()
        model.startMonitoring()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        button.highlight(true)
        popover.contentViewController?.view.window?.makeKey()
    }

    func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
        statusItem.button?.highlight(false)
        model.stopMonitoring()
    }

    func popoverDidClose(_ notification: Notification) {
        statusItem.button?.highlight(false)
        model.stopMonitoring()
    }

    // MARK: - Right-click context menu

    private func showContextMenu() {
        if popover.isShown {
            closePopover()
        }

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = true

        let openItem = NSMenuItem(title: "Open AppPolice", action: #selector(contextOpen(_:)), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)
        menu.addItem(.separator())

        let pauseItem = NSMenuItem(title: "Pause All Limits", action: #selector(contextTogglePause(_:)), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(pauseItem)

        let lowPowerItem = NSMenuItem(title: "Turn On Low Power Mode", action: #selector(contextToggleLowPower(_:)), keyEquivalent: "")
        lowPowerItem.target = self
        menu.addItem(lowPowerItem)

        let keepAwakeItem = NSMenuItem(title: "Keep Awake", action: nil, keyEquivalent: "")
        let keepAwakeMenu = NSMenu(title: "Keep Awake")
        for mode in KeepAwakeMode.allCases {
            let title: String
            switch mode {
            case .off: title = "Off"
            case .screen: title = "Screen — display stays on"
            case .mac: title = "Mac — display may sleep"
            }
            let item = NSMenuItem(title: title, action: #selector(contextKeepAwakeMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            keepAwakeMenu.addItem(item)
        }
        keepAwakeMenu.addItem(.separator())
        for minutes in AppModel.keepAwakeDurationOptions {
            let item = NSMenuItem(
                title: "Turn Off After: \(AppModel.keepAwakeDurationTitle(minutes))",
                action: #selector(contextKeepAwakeDuration(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = minutes
            keepAwakeMenu.addItem(item)
        }
        keepAwakeItem.submenu = keepAwakeMenu
        menu.addItem(keepAwakeItem)
        menu.addItem(.separator())

        let appearanceItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu(title: "Appearance")
        for mode in AppAppearance.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(contextAppearance(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            appearanceMenu.addItem(item)
        }
        appearanceItem.submenu = appearanceMenu
        menu.addItem(appearanceItem)
        menu.addItem(.separator())

        let preferencesItem = NSMenuItem(title: "Preferences…", action: #selector(contextPreferences(_:)), keyEquivalent: ",")
        preferencesItem.target = self
        menu.addItem(preferencesItem)

        let aboutItem = NSMenuItem(title: "About AppPolice", action: #selector(contextAbout(_:)), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit AppPolice", action: #selector(contextQuit(_:)), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        // Temporarily attach the menu so `performClick` displays it, then
        // restore normal left-click popover behavior.
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let pauseItem = menu.items.first(where: { $0.action == #selector(contextTogglePause(_:)) }) else { return }
        let count = model.activeLimits.count
        if count == 0 {
            pauseItem.title = "No Active Limits"
            pauseItem.isEnabled = false
        } else if model.allLimitsPaused {
            pauseItem.title = "Resume All Limits"
            pauseItem.isEnabled = true
        } else {
            pauseItem.title = "Pause All Limits"
            pauseItem.isEnabled = true
        }

        if let lowPowerItem = menu.items.first(where: { $0.action == #selector(contextToggleLowPower(_:)) }) {
            lowPowerItem.title = model.lowPowerModeActive ? "Turn Off Low Power Mode" : "Turn On Low Power Mode"
        }

        if let keepAwakeItem = menu.items.first(where: { $0.title == "Keep Awake" }),
           let submenu = keepAwakeItem.submenu {
            for item in submenu.items {
                if let raw = item.representedObject as? String, let mode = KeepAwakeMode(rawValue: raw) {
                    item.state = mode == model.keepAwakeMode ? .on : .off
                } else if item.action == #selector(contextKeepAwakeDuration(_:)) {
                    item.state = item.tag == model.keepAwakeDurationMinutes ? .on : .off
                }
            }
        }

        if let appearanceItem = menu.items.first(where: { $0.title == "Appearance" }),
           let submenu = appearanceItem.submenu {
            for item in submenu.items {
                if let raw = item.representedObject as? String, let mode = AppAppearance(rawValue: raw) {
                    item.state = mode == model.appearance ? .on : .off
                }
            }
        }
    }

    @objc private func contextKeepAwakeMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = KeepAwakeMode(rawValue: raw) else { return }
        model.setKeepAwakeMode(mode)
    }

    @objc private func contextKeepAwakeDuration(_ sender: NSMenuItem) {
        model.setKeepAwakeDuration(sender.tag)
    }

    @objc private func contextAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = AppAppearance(rawValue: raw) else { return }
        model.appearance = mode
    }

    @objc private func contextOpen(_ sender: Any?) {
        showPopover()
    }

    @objc private func contextTogglePause(_ sender: Any?) {
        model.toggleAllLimitsPaused()
    }

    @objc private func contextToggleLowPower(_ sender: Any?) {
        model.toggleLowPowerMode()
    }

    @objc private func contextPreferences(_ sender: Any?) {
        openPreferences?()
    }

    @objc private func contextAbout(_ sender: Any?) {
        openAbout?()
    }

    @objc private func contextQuit(_ sender: Any?) {
        quit?()
    }
}
