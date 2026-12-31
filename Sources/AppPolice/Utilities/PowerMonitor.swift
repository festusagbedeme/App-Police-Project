import Foundation
import IOKit
import IOKit.ps

/// Event-driven power source and battery monitor. IOKit calls back when the
/// power source changes and Foundation notifies on Low Power Mode transitions,
/// so this costs nothing while the Mac is idle. Battery health details are
/// read on demand (and on those events) from the AppleSmartBattery service.
final class PowerMonitor {
    private(set) var isOnBattery = false
    private(set) var batteryPercent: Int?
    private(set) var isCharging = false
    /// Minutes until empty (on battery) or until full (while charging), if known.
    private(set) var minutesRemaining: Int?
    private(set) var systemLowPowerModeEnabled = false

    // MARK: Battery health details (AppleSmartBattery)

    /// Full charge capacity as a percentage of the original design capacity.
    private(set) var batteryHealthPercent: Int?
    private(set) var batteryCondition: String?
    private(set) var cycleCount: Int?
    private(set) var ratedCycleCount: Int?
    /// Battery temperature in degrees Celsius.
    private(set) var batteryTemperatureC: Double?
    private(set) var fullChargeCapacity: Int?
    private(set) var designCapacity: Int?
    /// Signed power flow of the battery in watts: positive while charging,
    /// negative while discharging, nil when the battery is idle/fully charged.
    private(set) var batteryPowerWatts: Double?
    /// Whole-system draw in watts (from BatteryData.SystemPower), when known.
    private(set) var systemPowerWatts: Double?
    /// Wattage of the connected power adapter, when known.
    private(set) var adapterWatts: Int?

    /// Called on the main thread whenever one of the values above changes.
    var onChange: (() -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var lowPowerObserver: NSObjectProtocol?
    private var refreshTimer: Timer?
    private var isFullyCharged = false
    private var lastSnapshot = ""

    init() {
        refresh()
        lastSnapshot = snapshot
        installObservers()
    }

    deinit {
        refreshTimer?.invalidate()
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let lowPowerObserver {
            NotificationCenter.default.removeObserver(lowPowerObserver)
        }
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            nil,
            nil
        )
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

        // powerd also posts Darwin notifications when battery level or the
        // remaining-time estimate changes. React to those directly so the
        // menu bar percentage follows macOS without frequent polling.
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        let darwinCallback: CFNotificationCallback = { _, observer, _, _, _ in
            guard let observer else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async {
                monitor.refreshPowerSourceLight()
            }
        }
        for name in [
            "com.apple.system.powersources",
            "com.apple.system.powersources.percent",
            "com.apple.system.powersources.timeremaining"
        ] {
            CFNotificationCenterAddObserver(center, observer, darwinCallback, name as CFString, nil, .deliverImmediately)
        }
    }

    /// Re-read the current power source snapshot and battery details. Cheap;
    /// only called on events or when the user opens the battery UI.
    func refresh() {
        readPowerSource()
        readBatteryDetails()
        systemLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// Lightweight refresh used for percentage changes: skips the battery
    /// health / temperature / power-draw IORegistry reads, which are not
    /// needed just to keep the charge level current.
    private func refreshPowerSourceLight() {
        readPowerSource()
        systemLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        notifyIfChanged()
    }

    /// Re-read only the AppleSmartBattery details (health, cycle count,
    /// temperature, power draw) and notify if anything changed.
    func refreshBatteryDetails() {
        readBatteryDetails()
        notifyIfChanged()
    }

    // MARK: - Power source (IOPowerSources)

    private func readPowerSource() {
        var onBattery = false
        var percent: Int?
        var charging = false
        var charged = false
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
                charged = description[kIOPSIsChargedKey] as? Bool ?? false
                let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
                let maximum = description[kIOPSMaxCapacityKey] as? Int ?? 100
                if maximum > 0 {
                    percent = min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded())))
                }
                // Once the battery reports itself full, macOS's own indicator
                // shows 100% even when the raw capacity ratio is lower (worn
                // or charge-managed batteries can sit at, say, 96% while
                // charged). Match that so the menu bar doesn't stay below
                // what the system shows.
                if charged, !onBattery {
                    percent = 100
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
        isFullyCharged = charged
        minutesRemaining = remaining
        updateRefreshTimer()
    }

    /// Darwin notifications are the primary trigger for percentage updates;
    /// this slow fallback (one light check per minute) only runs while the
    /// battery can actually change (on battery, charging, or not yet full),
    /// and stops completely once plugged in and fully charged.
    private func updateRefreshTimer() {
        let shouldRun = batteryPercent != nil && (isOnBattery || isCharging || !isFullyCharged)
        if shouldRun {
            guard refreshTimer == nil else { return }
            let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
                self?.refreshPowerSourceLight()
            }
            timer.tolerance = 20
            RunLoop.main.add(timer, forMode: .common)
            refreshTimer = timer
        } else if let refreshTimer {
            refreshTimer.invalidate()
            self.refreshTimer = nil
        }
    }

    // MARK: - Battery details (AppleSmartBattery)

    private func property(_ service: io_service_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
    }

    /// Read the battery's health and telemetry from the I/O Registry. Handles
    /// the classic layout, values nested in the battery's `BatteryData`
    /// dictionary and the macOS 27 `AppleSmartBatteryPack` layout.
    private func readBatteryDetails() {
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != 0 else {
            clearBatteryDetails()
            return
        }
        defer { IOObjectRelease(battery) }

        var nested: [[String: Any]] = []
        if let data = property(battery, "BatteryData") as? [String: Any] {
            nested.append(data)
        }
        let pack = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBatteryPack"))
        if pack != 0 {
            if let data = property(pack, "BatteryData") as? [String: Any] {
                nested.append(data)
            }
            IOObjectRelease(pack)
        }

        func number(_ key: String) -> NSNumber? {
            if let value = property(battery, key) as? NSNumber { return value }
            for dictionary in nested {
                if let value = dictionary[key] as? NSNumber { return value }
            }
            return nil
        }
        func integer(_ key: String) -> Int? {
            guard let value = number(key)?.intValue else { return nil }
            return value
        }

        // Capacity: AppleRawMaxCapacity / FullChargeCapacity are in mAh on
        // every layout. Top-level MaxCapacity is mAh on Intel but a percentage
        // (100) on Apple silicon, so only use it when it clearly is not a
        // percentage.
        let design = integer("DesignCapacity")
        let full = positive(integer("AppleRawMaxCapacity"))
            ?? positive(integer("FullChargeCapacity"))
            ?? positive(integer("NominalChargeCapacity"))
            ?? integer("MaxCapacity").flatMap { $0 > 100 ? $0 : nil }

        var health: Int?
        if let design, design > 0, let full, full > 0 {
            health = Int((Double(full) / Double(design) * 100).rounded())
            health = min(100, max(0, health ?? 0))
        }

        let cycles = integer("CycleCount")
        let rated = positive(integer("DesignCycleCount9C"))

        // Temperature: VirtualTemperature (Apple silicon and newer layouts)
        // is in hundredths of a degree Celsius. The classic Intel top-level
        // `Temperature` key is published in Apple's historical SmartBattery
        // format: tenths of a kelvin.
        var temperature: Double?
        if let virtual = number("VirtualTemperature")?.doubleValue, virtual > 0 {
            temperature = virtual / 100.0
        } else if let raw = number("Temperature")?.doubleValue, raw > 0 {
#if arch(x86_64)
            temperature = raw / 10.0 - 273.15
#else
            temperature = raw / 100.0
#endif
        }
        if let value = temperature, !(value.isFinite) || value < -20 || value > 110 {
            temperature = nil
        }

        // Power flow: Voltage (mV) × Amperage (mA) gives watts. The battery
        // current is negative while discharging and positive while charging.
        var batteryWatts: Double?
        if let voltage = number("Voltage")?.doubleValue, voltage > 0,
           let current = number("InstantAmperage") ?? number("Amperage") {
            let ampsMilli = signedCurrent(current)
            let watts = voltage * ampsMilli / 1_000_000.0
            if abs(watts) >= 0.05 {
                batteryWatts = watts
            }
        }

        var systemWatts: Double?
        if let raw = number("SystemPower")?.doubleValue, raw > 0 {
            // SystemPower is reported in milliwatts.
            systemWatts = raw > 100 ? raw / 1000.0 : raw
        }

        var adapter: Int?
        if let details = property(battery, "AdapterDetails") as? [String: Any],
           let watts = (details["Watts"] as? NSNumber)?.intValue, watts > 0 {
            adapter = watts
        } else {
            for dictionary in nested {
                if let details = dictionary["AdapterDetails"] as? [String: Any],
                   let watts = (details["Watts"] as? NSNumber)?.intValue, watts > 0 {
                    adapter = watts
                    break
                }
            }
        }

        let permanentFailure = integer("PermanentFailureStatus") ?? 0
        var condition: String?
        if permanentFailure != 0 {
            condition = "Service Recommended"
        } else if let health {
            condition = health < 80 ? "Service Recommended" : "Normal"
        }

        batteryHealthPercent = health
        batteryCondition = condition
        cycleCount = cycles
        ratedCycleCount = rated
        batteryTemperatureC = temperature
        fullChargeCapacity = full
        designCapacity = design
        batteryPowerWatts = batteryWatts
        systemPowerWatts = systemWatts
        adapterWatts = adapter
    }

    private func clearBatteryDetails() {
        batteryHealthPercent = nil
        batteryCondition = nil
        cycleCount = nil
        ratedCycleCount = nil
        batteryTemperatureC = nil
        fullChargeCapacity = nil
        designCapacity = nil
        batteryPowerWatts = nil
        systemPowerWatts = nil
        adapterWatts = nil
    }

    private func positive(_ value: Int?) -> Int? {
        guard let value, value > 0 else { return nil }
        return value
    }

    /// Amperage is normally a signed value, but some firmware publishes it as
    /// an unsigned two's-complement number (e.g. 2^64 - 500 for -500 mA).
    private func signedCurrent(_ number: NSNumber) -> Double {
        let raw = number.doubleValue
        guard raw > 2_000_000_000 || raw < -2_000_000_000 else { return raw }
        let bits = number.uint64Value
        if bits <= UInt64(UInt32.max) {
            return Double(Int32(truncatingIfNeeded: UInt32(bits)))
        }
        return Double(Int64(bitPattern: bits))
    }

    private var snapshot: String {
        let temp = batteryTemperatureC.map { String(format: "%.2f", $0) } ?? "-"
        let watts = batteryPowerWatts.map { String(format: "%.2f", $0) } ?? "-"
        let sys = systemPowerWatts.map { String(format: "%.2f", $0) } ?? "-"
        let onBatteryValue = isOnBattery ? "1" : "0"
        let percentValue = batteryPercent.map(String.init) ?? "-"
        let chargingValue = isCharging ? "1" : "0"
        let remainingValue = minutesRemaining.map(String.init) ?? "-"
        let lowPowerValue = systemLowPowerModeEnabled ? "1" : "0"
        let healthValue = batteryHealthPercent.map(String.init) ?? "-"
        let conditionValue = batteryCondition ?? "-"
        let cycleValue = cycleCount.map(String.init) ?? "-"
        let ratedValue = ratedCycleCount.map(String.init) ?? "-"
        let fullValue = fullChargeCapacity.map(String.init) ?? "-"
        let designValue = designCapacity.map(String.init) ?? "-"
        let adapterValue = adapterWatts.map(String.init) ?? "-"
        let parts: [String] = [
            onBatteryValue, percentValue, chargingValue, remainingValue, lowPowerValue,
            healthValue, conditionValue, cycleValue, ratedValue, temp,
            fullValue, designValue, watts, sys, adapterValue
        ]
        return parts.joined(separator: "|")
    }

    private func notifyIfChanged() {
        let current = snapshot
        guard current != lastSnapshot else { return }
        lastSnapshot = current
        onChange?()
    }
}
