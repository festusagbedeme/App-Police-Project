import Foundation
import IOKit.ps

/// Event-driven power source monitor: AC/battery state, battery level and the
/// system's own Low Power Mode. No polling timers are used; IOKit calls back
/// when the power source changes and Foundation notifies on Low Power Mode
/// transitions, so this costs nothing while the Mac is idle.
final class PowerMonitor {
    private(set) var isOnBattery = false
    private(set) var batteryPercent: Int?
    private(set) var isCharging = false
    /// Minutes until empty (on battery) or until full (while charging), if known.
    private(set) var minutesRemaining: Int?
    private(set) var systemLowPowerModeEnabled = false

    /// Called on the main thread whenever one of the values above changes.
    var onChange: (() -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var lowPowerObserver: NSObjectProtocol?
    private var lastSnapshot = ""

    init() {
        refresh()
        lastSnapshot = snapshot
        installObservers()
    }

    deinit {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let lowPowerObserver {
            NotificationCenter.default.removeObserver(lowPowerObserver)
        }
    }

    private func installObservers() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async {
                monitor.refresh()
                monitor.notifyIfChanged()
            }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = source
        }

        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
            self?.notifyIfChanged()
        }
    }

    /// Re-read the current power source snapshot. Cheap; only called on events.
    func refresh() {
        var onBattery = false
        var percent: Int?
        var charging = false
        var remaining: Int?

        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let description = IOPSGetPowerSourceDescription(blob, source)?
                    .takeUnretainedValue() as? [String: Any] else { continue }
                let type = description[kIOPSTypeKey] as? String
                let isPresent = description[kIOPSIsPresentKey] as? Bool ?? true
                // Internal batteries are the ones that matter here; UPS devices
                // are ignored. Desktops simply have no entry.
                guard type == kIOPSInternalBatteryType, isPresent else { continue }

                let state = description[kIOPSPowerSourceStateKey] as? String
                onBattery = state == kIOPSBatteryPowerValue
                charging = description[kIOPSIsChargingKey] as? Bool ?? false
                let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
                let maximum = description[kIOPSMaxCapacityKey] as? Int ?? 100
                if maximum > 0 {
                    percent = min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded())))
                }
                if charging {
                    let toFull = description[kIOPSTimeToFullChargeKey] as? Int ?? -1
                    remaining = toFull > 0 ? toFull : nil
                } else {
                    let toEmpty = description[kIOPSTimeToEmptyKey] as? Int ?? -1
                    remaining = toEmpty > 0 ? toEmpty : nil
                }
                break
            }
        }

        isOnBattery = onBattery
        batteryPercent = percent
        isCharging = charging
        minutesRemaining = remaining
        systemLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private var snapshot: String {
        "\(isOnBattery)|\(batteryPercent.map(String.init) ?? "-")|\(isCharging)|\(minutesRemaining.map(String.init) ?? "-")|\(systemLowPowerModeEnabled)"
    }

    private func notifyIfChanged() {
        let current = snapshot
        guard current != lastSnapshot else { return }
        lastSnapshot = current
        onChange?()
    }
}
