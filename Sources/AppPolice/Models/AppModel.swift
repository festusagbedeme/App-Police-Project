import AppKit
import Combine
import PoliceCore

/// Central application state: process list, limits, settings and persistence.
///
/// All methods are expected to be called on the main thread. The model only
/// polls CPU usage while the dashboard popover is open (see `startMonitoring`
/// / `stopMonitoring`); when closed, work is limited to reacting to app launch
/// and termination notifications so saved limits can be restored.
final class AppModel: ObservableObject {
    enum Keys {
        static let sortBy = "APSortBy"
        static let orderAsc = "APOrderAsc"
        static let showSystemProcesses = "APShowSystemProcesses"
        static let launchAtLogin = "APLaunchAtLogin"
        static let restoreLimits = "APRestoreApplicationLimits"
        static let applicationLimits = "APApplicationLimits"
        static let taskScheduleInterval = "APProcCpulimTaskScheduleInterval"
        static let quickLimit = "APQuickLimit"
        static let lowPowerMode = "APLowPowerMode"
        static let lowPowerLimit = "APLowPowerLimit"
        static let autoLowPowerOnBattery = "APAutoLowPowerOnBattery"
        static let lowPowerThresholdPercent = "APLowPowerThresholdPercent"
        static let autoLowPowerSuppressed = "APAutoLowPowerSuppressed"
        static let throttleBackgroundApps = "APThrottleBackgroundApps"
        static let backgroundLimit = "APBackgroundLimit"
        static let appearance = "APAppearance"
        static let showBatteryInMenuBar = "APShowBatteryInMenuBar"
        static let keepAwakeDurationMinutes = "APKeepAwakeDurationMinutes"
        static let keepAwakeAutoOffLowBattery = "APKeepAwakeAutoOffLowBattery"
        static let keepAwakeLowBatteryPercent = "APKeepAwakeLowBatteryPercent"
        static let keepAwakeAutoOffHeat = "APKeepAwakeAutoOffHeat"
        static let keepAwakeHeatThresholdC = "APKeepAwakeHeatThresholdC"
    }

    /// Limits offered for the one-click "Police" buttons, as fractions of one core.
    static let quickLimitOptions: [Double] = [0.10, 0.25, 0.50, 1.0]
    /// Per-application cap applied while Low Power Mode is on.
    static let lowPowerLimitOptions: [Double] = [0.05, 0.10, 0.25, 0.50]
    /// Cap applied to applications running in the background.
    static let backgroundLimitOptions: [Double] = [0.05, 0.10, 0.25]
    /// Battery percentages at which automatic Low Power Mode kicks in.
    /// 95% lets people keep Low Power Mode on for almost the whole time they
    /// are unplugged if they prefer maximum battery life.
    static let lowPowerThresholdOptions: [Int] = [20, 30, 40, 50, 60, 70, 80, 90, 95]
    /// Keep Awake session lengths in minutes (0 = until turned off).
    static let keepAwakeDurationOptions: [Int] = [0, 30, 60, 120, 240, 480]
    /// Low battery levels (percent) at which Keep Awake switches itself off.
    static let keepAwakeLowBatteryOptions: [Int] = [10, 15, 20, 25]
    /// Battery temperatures (°C) at which Keep Awake switches itself off.
    static let keepAwakeHeatOptions: [Int] = [40, 45, 50]

    static func keepAwakeDurationTitle(_ minutes: Int) -> String {
        switch minutes {
        case 0: return "Until Turned Off"
        case 30: return "30 Minutes"
        case 60: return "1 Hour"
        case 120: return "2 Hours"
        case 240: return "4 Hours"
        case 480: return "8 Hours"
        default: return "\(minutes) Minutes"
        }
    }

    static func keepAwakeDurationShortTitle(_ minutes: Int) -> String {
        switch minutes {
        case 0: return "Until Off"
        case 30: return "30m"
        case 60: return "1h"
        case 120: return "2h"
        case 240: return "4h"
        case 480: return "8h"
        default: return "\(minutes)m"
        }
    }

    // MARK: - Settings (persisted in UserDefaults, compatible with v1.1)

    @Published var showSystemProcesses: Bool {
        didSet {
            guard showSystemProcesses != oldValue else { return }
            defaults.set(showSystemProcesses, forKey: Keys.showSystemProcesses)
            if isMonitoring { refreshNow() }
        }
    }

    @Published var restoreApplicationLimits: Bool {
        didSet {
            guard restoreApplicationLimits != oldValue else { return }
            defaults.set(restoreApplicationLimits, forKey: Keys.restoreLimits)
        }
    }

    @Published var sortKey: SortKey {
        didSet {
            guard sortKey != oldValue else { return }
            defaults.set(sortKey.rawValue, forKey: Keys.sortBy)
            // Sorting by CPU is most useful with the heaviest process first.
            if sortKey == .cpu && oldValue != .cpu {
                orderAscending = false
            }
        }
    }

    @Published var orderAscending: Bool {
        didSet {
            guard orderAscending != oldValue else { return }
            defaults.set(orderAscending, forKey: Keys.orderAsc)
        }
    }

    @Published var limiterIntervalMs: Int {
        didSet {
            guard limiterIntervalMs != oldValue else { return }
            defaults.set(limiterIntervalMs * 1_000_000, forKey: Keys.taskScheduleInterval)
            applyLimiterInterval()
        }
    }

    /// CPU limit applied by the per-row "Police" button and by "Police All".
    @Published var quickLimit: Double {
        didSet {
            guard quickLimit != oldValue else { return }
            defaults.set(quickLimit, forKey: Keys.quickLimit)
        }
    }

    /// User-facing "Low Power Mode": caps every application to `lowPowerLimit`,
    /// slows down AppPolice's own refresh rate and reduces limiter wakeups.
    @Published private(set) var lowPowerModeActive: Bool = false

    /// Per-application cap used while Low Power Mode is active.
    @Published var lowPowerLimit: Double {
        didSet {
            guard lowPowerLimit != oldValue else { return }
            defaults.set(lowPowerLimit, forKey: Keys.lowPowerLimit)
            if lowPowerModeActive { reconcilePolicies() }
        }
    }

    /// Automatically engage Low Power Mode when running on battery at or below
    /// `lowPowerThresholdPercent`.
    @Published var autoLowPowerOnBattery: Bool {
        didSet {
            guard autoLowPowerOnBattery != oldValue else { return }
            defaults.set(autoLowPowerOnBattery, forKey: Keys.autoLowPowerOnBattery)
            if !autoLowPowerOnBattery && autoLowPowerEngaged {
                // Switching the automatic battery rule off while it is what
                // turned Low Power Mode on behaves like turning the mode off
                // by hand: every policed app is released.
                setLowPowerMode(false)
            } else {
                evaluateAutoLowPower()
            }
        }
    }

    @Published var lowPowerThresholdPercent: Int {
        didSet {
            guard lowPowerThresholdPercent != oldValue else { return }
            defaults.set(lowPowerThresholdPercent, forKey: Keys.lowPowerThresholdPercent)
            evaluateAutoLowPower()
        }
    }

    /// CPU-friendly feature: cap non-frontmost applications.
    @Published var throttleBackgroundApps: Bool {
        didSet {
            guard throttleBackgroundApps != oldValue else { return }
            defaults.set(throttleBackgroundApps, forKey: Keys.throttleBackgroundApps)
            reconcilePolicies()
        }
    }

    @Published var backgroundLimit: Double {
        didSet {
            guard backgroundLimit != oldValue else { return }
            defaults.set(backgroundLimit, forKey: Keys.backgroundLimit)
            if throttleBackgroundApps { reconcilePolicies() }
        }
    }

    /// App-level appearance: follow macOS or force Light/Dark for AppPolice.
    @Published var appearance: AppAppearance {
        didSet {
            guard appearance != oldValue else { return }
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            applyAppearance()
        }
    }

    /// Show the battery percentage next to the shield in the menu bar.
    @Published var showBatteryInMenuBar: Bool {
        didSet {
            guard showBatteryInMenuBar != oldValue else { return }
            defaults.set(showBatteryInMenuBar, forKey: Keys.showBatteryInMenuBar)
        }
    }

    /// Session length for Keep Awake, in minutes (0 = until turned off).
    @Published var keepAwakeDurationMinutes: Int {
        didSet {
            guard keepAwakeDurationMinutes != oldValue else { return }
            defaults.set(keepAwakeDurationMinutes, forKey: Keys.keepAwakeDurationMinutes)
        }
    }

    @Published var keepAwakeAutoOffLowBattery: Bool {
        didSet {
            guard keepAwakeAutoOffLowBattery != oldValue else { return }
            defaults.set(keepAwakeAutoOffLowBattery, forKey: Keys.keepAwakeAutoOffLowBattery)
            evaluateKeepAwakeLowBattery()
        }
    }

    @Published var keepAwakeLowBatteryPercent: Int {
        didSet {
            guard keepAwakeLowBatteryPercent != oldValue else { return }
            defaults.set(keepAwakeLowBatteryPercent, forKey: Keys.keepAwakeLowBatteryPercent)
            evaluateKeepAwakeLowBattery()
        }
    }

    @Published var keepAwakeAutoOffHeat: Bool {
        didSet {
            guard keepAwakeAutoOffHeat != oldValue else { return }
            defaults.set(keepAwakeAutoOffHeat, forKey: Keys.keepAwakeAutoOffHeat)
            heatStrikeCount = 0
        }
    }

    @Published var keepAwakeHeatThresholdC: Int {
        didSet {
            guard keepAwakeHeatThresholdC != oldValue else { return }
            defaults.set(keepAwakeHeatThresholdC, forKey: Keys.keepAwakeHeatThresholdC)
            heatStrikeCount = 0
        }
    }

    @Published private(set) var launchAtLogin: Bool = false
    @Published private(set) var launchAtLoginError: String?

    // MARK: Keep Awake (session state; released when AppPolice quits)

    @Published private(set) var keepAwakeMode: KeepAwakeMode = .off
    @Published private(set) var keepAwakeEndDate: Date?
    /// Set when Keep Awake turned itself off (timer, low battery or heat).
    @Published private(set) var keepAwakeNotice: String?
    @Published private(set) var keepAwakeTick: Date = Date()

    // MARK: Power & battery status (read-only mirrors of PowerMonitor)

    @Published private(set) var isOnBattery: Bool = false
    @Published private(set) var batteryPercent: Int?
    @Published private(set) var isCharging: Bool = false
    @Published private(set) var batteryMinutesRemaining: Int?
    @Published private(set) var systemLowPowerModeEnabled: Bool = false
    @Published private(set) var batteryHealthPercent: Int?
    @Published private(set) var batteryCondition: String?
    @Published private(set) var batteryCycleCount: Int?
    @Published private(set) var batteryRatedCycleCount: Int?
    @Published private(set) var batteryTemperatureC: Double?
    @Published private(set) var batteryFullChargeCapacity: Int?
    @Published private(set) var batteryDesignCapacity: Int?
    @Published private(set) var batteryPowerWatts: Double?
    @Published private(set) var batterySystemPowerWatts: Double?
    @Published private(set) var adapterWatts: Int?

    // MARK: - Runtime state

    @Published private(set) var processes: [ProcessItem] = []
    @Published private(set) var activeLimits: [pid_t: ActiveLimit] = [:]
    @Published private(set) var savedLimits: [String: Double] = [:]
    @Published private(set) var allLimitsPaused: Bool = false

    let cores: Int
    let currentUser: String

    private let defaults = UserDefaults.standard
    private let sampler: ProcessSampler
    private let power: PowerMonitor
    private let keepAwake = KeepAwakeController()
    private let myBundleIdentifier = Bundle.main.bundleIdentifier
    private let debugAppearanceOverride: AppAppearance?
    private var isMonitoring = false
    private var refreshTimer: Timer?
    private var primeTimer: Timer?
    private var resumeRetryWorkItem: DispatchWorkItem?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var lastActiveAppPID: pid_t?
    private var keepAwakeTickTimer: Timer?
    private var keepAwakeEndTimer: Timer?
    private var heatStrikeCount = 0

    /// True when Low Power Mode was switched on by the automatic battery rule
    /// (so it can be switched off again when power is reconnected or the
    /// battery recovers).
    private var autoLowPowerEngaged = false
    /// Set when the user turns Low Power Mode off by hand while the battery is
    /// still low, so the automatic rule does not immediately switch it back on.
    private var autoLowPowerSuppressed = false

    /// Limits applied on behalf of a policy (Low Power Mode or background
    /// throttling). `previousLimit` is the manual limit to fall back to once
    /// the policy stops applying; `overridden` is set when the user explicitly
    /// changes the limit while the policy is active.
    private struct PolicyEntry {
        var previousLimit: Double
        var startTime: UInt64
        var overridden: Bool
    }

    private var policyEntries: [pid_t: PolicyEntry] = [:]

    // MARK: - Lifecycle

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.sortBy: SortKey.name.rawValue,
            Keys.orderAsc: true,
            Keys.showSystemProcesses: false,
            Keys.launchAtLogin: false,
            Keys.restoreLimits: false,
            Keys.taskScheduleInterval: 30_000_000,
            Keys.quickLimit: 0.25,
            Keys.lowPowerMode: false,
            Keys.lowPowerLimit: 0.25,
            Keys.autoLowPowerOnBattery: false,
            Keys.lowPowerThresholdPercent: 30,
            Keys.autoLowPowerSuppressed: false,
            Keys.throttleBackgroundApps: false,
            Keys.backgroundLimit: 0.10,
            Keys.appearance: AppAppearance.system.rawValue,
            Keys.showBatteryInMenuBar: false,
            Keys.keepAwakeDurationMinutes: 0,
            Keys.keepAwakeAutoOffLowBattery: true,
            Keys.keepAwakeLowBatteryPercent: 15,
            Keys.keepAwakeAutoOffHeat: true,
            Keys.keepAwakeHeatThresholdC: 45
        ])

        cores = max(1, Int(system_ncpu()))
        currentUser = NSUserName()
        sampler = ProcessSampler(cores: cores)
        power = PowerMonitor()

        sortKey = SortKey(rawValue: defaults.integer(forKey: Keys.sortBy)) ?? .name
        orderAscending = defaults.bool(forKey: Keys.orderAsc)
        showSystemProcesses = defaults.bool(forKey: Keys.showSystemProcesses)
        restoreApplicationLimits = defaults.bool(forKey: Keys.restoreLimits)
        let storedInterval = defaults.integer(forKey: Keys.taskScheduleInterval)
        limiterIntervalMs = storedInterval > 0 ? max(1, storedInterval / 1_000_000) : 30
        let storedQuickLimit = defaults.double(forKey: Keys.quickLimit)
        if Self.quickLimitOptions.contains(where: { abs($0 - storedQuickLimit) < 0.0001 }) {
            quickLimit = storedQuickLimit
        } else {
            quickLimit = 0.25
        }
        savedLimits = Self.loadSavedLimits(from: defaults)

        lowPowerModeActive = defaults.bool(forKey: Keys.lowPowerMode)
        lowPowerLimit = Self.allowedLimit(defaults.double(forKey: Keys.lowPowerLimit),
                                          options: Self.lowPowerLimitOptions,
                                          fallback: 0.25)
        autoLowPowerOnBattery = defaults.bool(forKey: Keys.autoLowPowerOnBattery)
        let storedThreshold = defaults.integer(forKey: Keys.lowPowerThresholdPercent)
        lowPowerThresholdPercent = Self.lowPowerThresholdOptions.contains(storedThreshold) ? storedThreshold : 30
        autoLowPowerSuppressed = defaults.bool(forKey: Keys.autoLowPowerSuppressed)
        throttleBackgroundApps = defaults.bool(forKey: Keys.throttleBackgroundApps)
        backgroundLimit = Self.allowedLimit(defaults.double(forKey: Keys.backgroundLimit),
                                            options: Self.backgroundLimitOptions,
                                            fallback: 0.10)

        let environment = ProcessInfo.processInfo.environment
        if let raw = environment["APPOLICE_DEBUG_APPEARANCE"],
           let parsed = AppAppearance(rawValue: raw) {
            debugAppearanceOverride = parsed
        } else {
            debugAppearanceOverride = nil
        }
        appearance = AppAppearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        showBatteryInMenuBar = defaults.bool(forKey: Keys.showBatteryInMenuBar)

        let storedDuration = defaults.integer(forKey: Keys.keepAwakeDurationMinutes)
        keepAwakeDurationMinutes = Self.keepAwakeDurationOptions.contains(storedDuration) ? storedDuration : 0
        keepAwakeAutoOffLowBattery = defaults.bool(forKey: Keys.keepAwakeAutoOffLowBattery)
        let storedLowBattery = defaults.integer(forKey: Keys.keepAwakeLowBatteryPercent)
        keepAwakeLowBatteryPercent = Self.keepAwakeLowBatteryOptions.contains(storedLowBattery) ? storedLowBattery : 15
        keepAwakeAutoOffHeat = defaults.bool(forKey: Keys.keepAwakeAutoOffHeat)
        let storedHeat = defaults.integer(forKey: Keys.keepAwakeHeatThresholdC)
        keepAwakeHeatThresholdC = Self.keepAwakeHeatOptions.contains(storedHeat) ? storedHeat : 45

        let loginEnabled = LaunchAtLogin.isEnabled
        launchAtLogin = loginEnabled
        defaults.set(loginEnabled, forKey: Keys.launchAtLogin)

        // Seed the power snapshot and start listening for power-source changes.
        applyPowerSnapshot()
        if let front = NSWorkspace.shared.frontmostApplication,
           front.activationPolicy == .regular,
           front.processIdentifier > 0 {
            lastActiveAppPID = front.processIdentifier
        }
        power.onChange = { [weak self] in self?.handlePowerChange() }
        applyAppearance()
    }

    deinit {
        refreshTimer?.invalidate()
        primeTimer?.invalidate()
        keepAwakeTickTimer?.invalidate()
        keepAwakeEndTimer?.invalidate()
        resumeRetryWorkItem?.cancel()
        keepAwake.stop()
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { center.removeObserver($0) }
    }

    /// Called once at application launch.
    func start() {
        applyLimiterInterval()

        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            self?.handleAppLaunched(note)
        })
        workspaceObservers.append(center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            self?.handleAppTerminated(note)
        })
        workspaceObservers.append(center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            self?.handleAppActivated(note)
        })

        restoreInitialLimits()
        applyPowerSnapshot()
        evaluateAutoLowPower()
        reconcilePolicies()
        applyDebugHooksIfNeeded()
        applyDebugKeepAwakeIfNeeded()
        applyDebugLowPowerOffTestIfNeeded()
    }

    /// Test-only hook: exercises turning Low Power Mode off by hand after
    /// startup and prints the resulting state so the release-all behaviour can
    /// be verified without UI scripting.
    private func applyDebugLowPowerOffTestIfNeeded() {
        let environment = ProcessInfo.processInfo.environment
        guard environment["APPOLICE_DEBUG_LPM_OFF_TEST"] == "1" else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            let before = "lpm=\(self.lowPowerModeActive) active=\(self.activeLimits.count) saved=\(self.savedLimits.count) policies=\(self.policyEntries.count) throttle=\(self.throttleBackgroundApps)"
            self.setLowPowerMode(false)
            let after = "lpm=\(self.lowPowerModeActive) active=\(self.activeLimits.count) saved=\(self.savedLimits.count) policies=\(self.policyEntries.count) throttle=\(self.throttleBackgroundApps) suppressed=\(self.autoLowPowerSuppressed)"
            FileHandle.standardError.write(Data("LPM_OFF_TEST before: \(before)\nLPM_OFF_TEST after: \(after)\n".utf8))
            NSApp.terminate(nil)
        }
    }

    /// Stop background work and release the Keep Awake assertion when quitting.
    func shutdown() {
        stopMonitoring()
        stopKeepAwake(notice: nil)
    }

    private func applyDebugKeepAwakeIfNeeded() {
        let environment = ProcessInfo.processInfo.environment
        guard let raw = environment["APPOLICE_DEBUG_KEEP_AWAKE"],
              let mode = KeepAwakeMode(rawValue: raw),
              mode != .off else { return }
        let minutes = Int(environment["APPOLICE_DEBUG_KEEP_AWAKE_MINUTES"] ?? "") ?? keepAwakeDurationMinutes
        engageKeepAwake(mode: mode, durationMinutes: minutes)
    }

    /// Test-only hooks driven by environment variables. They are inert during
    /// normal use and let automated checks throttle a sample process or show
    /// the paused state without UI scripting.
    private func applyDebugHooksIfNeeded() {
        let environment = ProcessInfo.processInfo.environment
        guard let name = environment["APPOLICE_DEBUG_LIMIT_NAME"],
              let value = Double(environment["APPOLICE_DEBUG_LIMIT_VALUE"] ?? ""),
              value > 0 else {
            return
        }
        let sampled = sampler.collect(includeSystem: true)
        sampler.resetBaselines()
        guard let process = sampled.first(where: { $0.name == name }) else { return }
        let normalized = max(LimitScale.minimumLimit, value)
        proc_cpulim_set(process.pid, Float(normalized))
        activeLimits[process.pid] = ActiveLimit(
            pid: process.pid,
            name: process.name,
            startTime: process.startTime,
            limit: normalized
        )
        if !allLimitsPaused {
            ensureLimiterRunning()
        }
        if environment["APPOLICE_DEBUG_PAUSE"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.setAllLimitsPaused(true)
            }
            if environment["APPOLICE_DEBUG_RESUME"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                    self?.setAllLimitsPaused(false)
                }
            }
        }
    }

    // MARK: - Monitoring (CPU polling only while the dashboard is visible)

    var isMonitoringProcesses: Bool { isMonitoring }

    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        sampler.resetBaselines()
        keepAwakeTick = Date()
        refreshNow()

        // A quick second sample gives near-instant CPU readings after opening.
        let prime = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
            self?.refreshNow()
        }
        RunLoop.main.add(prime, forMode: .common)
        primeTimer = prime

        scheduleRefreshTimer()
    }

    /// UI CPU sampling cadence. Low Power Mode stretches it to 3 s to cut
    /// wakeups; sampling never runs at all while the dashboard is closed.
    private var refreshInterval: TimeInterval { lowPowerModeActive ? 3.0 : 1.0 }

    private func scheduleRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        guard isMonitoring else { return }
        let timer = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        primeTimer?.invalidate()
        primeTimer = nil
        refreshTimer?.invalidate()
        refreshTimer = nil
        sampler.resetBaselines()
    }

    /// Enumerate processes, apply/restore limits and publish a fresh snapshot.
    func refreshNow() {
        let sampled = sampler.collect(includeSystem: showSystemProcesses)
        var limits = activeLimits
        var needResume = false
        var seen = Set<pid_t>()
        seen.reserveCapacity(sampled.count)

        for process in sampled {
            seen.insert(process.pid)

            if var active = limits[process.pid], active.startTime != process.startTime {
                if active.startTime == 0 {
                    // The process was first seen through a notification before
                    // its start time could be read; complete the record.
                    active.startTime = process.startTime
                    limits[process.pid] = active
                } else {
                    // The PID has been reused by a different process.
                    proc_cpulim_set(process.pid, 0)
                    limits.removeValue(forKey: process.pid)
                    policyEntries.removeValue(forKey: process.pid)
                }
            }

            if limits[process.pid] == nil,
               restoreApplicationLimits,
               let stored = savedLimits[process.name],
               stored > 0 {
                proc_cpulim_set(process.pid, Float(stored))
                limits[process.pid] = ActiveLimit(
                    pid: process.pid,
                    name: process.name,
                    startTime: process.startTime,
                    limit: stored
                )
                needResume = true
            }
        }

        // Clean up limits of processes that no longer exist. When system
        // processes are hidden we only check whether the PID is still alive.
        for pid in Array(limits.keys) where !seen.contains(pid) {
            let isDead: Bool
            if showSystemProcesses {
                isDead = true
            } else {
                let result = kill(pid, 0)
                isDead = (result != 0 && errno == ESRCH)
            }
            if isDead {
                proc_cpulim_set(pid, 0)
                limits.removeValue(forKey: pid)
                policyEntries.removeValue(forKey: pid)
            }
        }

        if limits.isEmpty && allLimitsPaused {
            allLimitsPaused = false
        }

        activeLimits = limits

        if needResume && !allLimitsPaused && !limits.isEmpty {
            ensureLimiterRunning()
        }

        processes = sampled.map { process in
            ProcessItem(
                pid: process.pid,
                name: process.name,
                kind: process.kind,
                icon: process.icon,
                user: process.user,
                startTime: process.startTime,
                cpu: process.cpu,
                limit: limits[process.pid]?.limit ?? 0
            )
        }

        // Re-evaluate policy limits (Low Power Mode / background throttling)
        // for the freshly enumerated applications.
        reconcilePolicies()
    }

    // MARK: - Limits

    /// Apply a limit to a process. Pass `persist: false` while a slider is
    /// being dragged and call `commitLimit` once the drag ends.
    func setLimit(_ limit: Double, for item: ProcessItem, persist: Bool = true) {
        let normalized: Double = limit <= 0 ? 0 : max(LimitScale.minimumLimit, limit)

        // An explicit user change always wins over a policy cap. The new value
        // becomes the limit to keep once the policy stops applying.
        if policyEntries[item.pid] != nil {
            policyEntries[item.pid]?.previousLimit = normalized
            policyEntries[item.pid]?.overridden = true
        }

        var limits = activeLimits
        if normalized == 0 {
            limits.removeValue(forKey: item.pid)
        } else {
            limits[item.pid] = ActiveLimit(
                pid: item.pid,
                name: item.name,
                startTime: item.startTime,
                limit: normalized
            )
        }
        activeLimits = limits

        if let index = processes.firstIndex(where: { $0.pid == item.pid }) {
            processes[index].limit = normalized
        }

        proc_cpulim_set(item.pid, Float(normalized))

        if normalized > 0 && !allLimitsPaused {
            ensureLimiterRunning()
        } else if normalized == 0 && limits.isEmpty && allLimitsPaused {
            allLimitsPaused = false
        }

        if persist {
            persistLimit(name: item.name, limit: normalized)
        }
    }

    /// Persist the limit currently applied to a process (used after dragging).
    func commitLimit(for item: ProcessItem) {
        let current = activeLimits[item.pid]?.limit ?? 0
        persistLimit(name: item.name, limit: current)
    }

    private func persistLimit(name: String, limit: Double) {
        guard !name.isEmpty else { return }
        var stored = savedLimits
        if limit <= 0 {
            stored.removeValue(forKey: name)
        } else {
            stored[name] = limit
        }
        savedLimits = stored
        defaults.set(stored, forKey: Keys.applicationLimits)
    }

    /// One-click police toggle attached to each process row: applies the
    /// quick limit, or releases the process if it is already limited.
    func togglePolice(for item: ProcessItem) {
        if activeLimits[item.pid] != nil {
            setLimit(0, for: item)
        } else {
            setLimit(quickLimit, for: item)
        }
    }

    /// Apply the quick limit to every process in `items` in one batch and
    /// persist the resulting limits once.
    func policeAll(_ items: [ProcessItem]) {
        let limit = quickLimit
        var limits = activeLimits
        var stored = savedLimits
        var changed = false

        for item in items where limits[item.pid] == nil {
            limits[item.pid] = ActiveLimit(
                pid: item.pid,
                name: item.name,
                startTime: item.startTime,
                limit: limit
            )
            if let index = processes.firstIndex(where: { $0.pid == item.pid }) {
                processes[index].limit = limit
            }
            proc_cpulim_set(item.pid, Float(limit))
            if !item.name.isEmpty {
                stored[item.name] = limit
            }
            if policyEntries[item.pid] != nil {
                policyEntries[item.pid]?.previousLimit = limit
                policyEntries[item.pid]?.overridden = true
            }
            changed = true
        }

        guard changed else { return }
        activeLimits = limits
        savedLimits = stored
        defaults.set(stored, forKey: Keys.applicationLimits)
        if !allLimitsPaused {
            ensureLimiterRunning()
        }
    }

    /// Remove active and saved limits for every process in `items`.
    func releaseAll(_ items: [ProcessItem]) {
        var limits = activeLimits
        var stored = savedLimits
        var changed = false

        for item in items {
            if limits.removeValue(forKey: item.pid) != nil {
                proc_cpulim_set(item.pid, 0)
                changed = true
            }
            if !item.name.isEmpty, stored.removeValue(forKey: item.name) != nil {
                changed = true
            }
            if let index = processes.firstIndex(where: { $0.pid == item.pid }) {
                processes[index].limit = 0
            }
            if policyEntries[item.pid] != nil {
                policyEntries[item.pid]?.previousLimit = 0
                policyEntries[item.pid]?.overridden = true
            }
        }

        guard changed else { return }
        activeLimits = limits
        savedLimits = stored
        defaults.set(stored, forKey: Keys.applicationLimits)
        if limits.isEmpty && allLimitsPaused {
            allLimitsPaused = false
        }
    }

    func toggleAllLimitsPaused() {
        setAllLimitsPaused(!allLimitsPaused)
    }

    func setAllLimitsPaused(_ paused: Bool) {
        guard paused != allLimitsPaused else { return }
        guard !activeLimits.isEmpty || !paused else { return }

        if paused {
            allLimitsPaused = true
            resumeRetryWorkItem?.cancel()
            proc_cpulim_suspend()
        } else {
            allLimitsPaused = false
            ensureLimiterRunning()
        }
    }

    /// Remove every active and saved limit.
    func clearAllLimits() {
        for pid in activeLimits.keys {
            proc_cpulim_set(pid, 0)
        }
        activeLimits = [:]
        savedLimits = [:]
        policyEntries.removeAll()
        defaults.removeObject(forKey: Keys.applicationLimits)
        allLimitsPaused = false
        for index in processes.indices {
            processes[index].limit = 0
        }
        // Active policies (Low Power Mode / background throttling) keep
        // governing applications; only saved and manual limits are cleared.
        reconcilePolicies()
    }

    /// Make sure the limiter is running. A short retry covers the brief race
    /// while a previous suspension is still winding down on its queue.
    private func ensureLimiterRunning() {
        guard !allLimitsPaused, !activeLimits.isEmpty else { return }
        proc_cpulim_resume()
        resumeRetryWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.allLimitsPaused, !self.activeLimits.isEmpty else { return }
            proc_cpulim_resume()
        }
        resumeRetryWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    // MARK: - Login item

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.setEnabled(enabled)
            let status = LaunchAtLogin.status
            launchAtLogin = (status == .enabled || status == .requiresApproval)
            if status == .requiresApproval {
                launchAtLoginError = "Approve AppPolice in System Settings → General → Login Items."
            } else {
                launchAtLoginError = nil
            }
        } catch {
            launchAtLogin = LaunchAtLogin.isEnabled
            launchAtLoginError = error.localizedDescription
        }
        defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
    }

    // MARK: - Limiter interval

    var limiterIntervalOptions: [Int] {
        var options = [10, 20, 30, 50]
        if !options.contains(limiterIntervalMs) {
            options.append(limiterIntervalMs)
            options.sort()
        }
        return options
    }

    private func applyLimiterInterval() {
        let base = max(1, limiterIntervalMs)
        // Low Power Mode stretches the limiter interval to at least 50 ms to
        // cut wakeups while still throttling smoothly.
        let effective = lowPowerModeActive ? max(base, 50) : base
        let nanoseconds = UInt32(clamping: effective * 1_000_000)
        proc_cpulim_schedule_interval(nanoseconds, nil)
    }

    // MARK: - Low Power Mode & power source

    /// Turn the software Low Power Mode on or off explicitly. Switching it
    /// off releases every policed app: policy caps, background throttling,
    /// manual limits and their saved copies are all cleared so nothing keeps
    /// running capped after the mode is turned off.
    func setLowPowerMode(_ enabled: Bool) {
        autoLowPowerEngaged = false
        if enabled {
            autoLowPowerSuppressed = false
            defaults.set(false, forKey: Keys.autoLowPowerSuppressed)
            setLowPowerModeInternal(true)
            return
        }

        if autoLowPowerOnBattery, isOnBattery,
           let percent = batteryPercent, percent <= lowPowerThresholdPercent {
            // Stay off by hand until the battery recovers or power returns.
            autoLowPowerSuppressed = true
            defaults.set(true, forKey: Keys.autoLowPowerSuppressed)
        } else if autoLowPowerSuppressed {
            autoLowPowerSuppressed = false
            defaults.set(false, forKey: Keys.autoLowPowerSuppressed)
        }

        let wasActive = lowPowerModeActive
        // Stop background throttling first so reconcilePolicies() cannot
        // re-police apps while Low Power Mode is winding down.
        if throttleBackgroundApps {
            throttleBackgroundApps = false
        }
        setLowPowerModeInternal(false)
        if wasActive {
            releaseAllLimitsAfterLowPowerOff()
        }
    }

    /// Release every remaining limit (including saved limits) after the user
    /// switches Low Power Mode off, so no application is left policed.
    private func releaseAllLimitsAfterLowPowerOff() {
        for pid in activeLimits.keys {
            proc_cpulim_set(pid, 0)
        }
        activeLimits = [:]
        savedLimits = [:]
        policyEntries.removeAll()
        defaults.removeObject(forKey: Keys.applicationLimits)
        if allLimitsPaused {
            allLimitsPaused = false
        }
        for index in processes.indices {
            processes[index].limit = 0
        }
    }

    func toggleLowPowerMode() {
        setLowPowerMode(!lowPowerModeActive)
    }

    /// `persist` is false while Low Power Mode is being driven by the battery
    /// rule: that state is re-derived from the current power source on every
    /// launch instead of being saved as if the user had toggled it.
    private func setLowPowerModeInternal(_ enabled: Bool, persist: Bool = true) {
        guard enabled != lowPowerModeActive else { return }
        lowPowerModeActive = enabled
        if persist {
            defaults.set(enabled, forKey: Keys.lowPowerMode)
        }
        // The limiter interval and UI sampling cadence both depend on the mode.
        applyLimiterInterval()
        if isMonitoring { scheduleRefreshTimer() }
        reconcilePolicies()
    }

    private func applyPowerSnapshot() {
        isOnBattery = power.isOnBattery
        batteryPercent = power.batteryPercent
        isCharging = power.isCharging
        batteryMinutesRemaining = power.minutesRemaining
        systemLowPowerModeEnabled = power.systemLowPowerModeEnabled
        batteryHealthPercent = power.batteryHealthPercent
        batteryCondition = power.batteryCondition
        batteryCycleCount = power.cycleCount
        batteryRatedCycleCount = power.ratedCycleCount
        batteryTemperatureC = power.batteryTemperatureC
        batteryFullChargeCapacity = power.fullChargeCapacity
        batteryDesignCapacity = power.designCapacity
        batteryPowerWatts = power.batteryPowerWatts
        batterySystemPowerWatts = power.systemPowerWatts
        adapterWatts = power.adapterWatts
    }

    private func handlePowerChange() {
        applyPowerSnapshot()
        evaluateAutoLowPower()
        evaluateKeepAwakeLowBattery()
    }

    /// Re-read battery health, temperature and power details (called when the
    /// user opens the battery UI).
    func refreshBatteryDetails() {
        power.refreshBatteryDetails()
        applyPowerSnapshot()
    }

    // MARK: - Appearance

    private func applyAppearance() {
        let effective = debugAppearanceOverride ?? appearance
        NSApplication.shared.appearance = effective.nsAppearance
    }

    // MARK: - Keep Awake

    /// Turn Keep Awake on in the given mode using the currently selected
    /// session length, or turn it off.
    func setKeepAwakeMode(_ mode: KeepAwakeMode) {
        if mode == .off {
            stopKeepAwake(notice: nil)
        } else if keepAwakeMode == mode {
            return
        } else {
            engageKeepAwake(mode: mode, durationMinutes: keepAwakeDurationMinutes)
        }
    }

    /// Quick toggle used by the dashboard header button: starts Screen mode,
    /// or turns off whichever Keep Awake mode is active.
    func toggleKeepAwake() {
        if keepAwakeMode == .off {
            engageKeepAwake(mode: .screen, durationMinutes: keepAwakeDurationMinutes)
        } else {
            stopKeepAwake(notice: nil)
        }
    }

    /// Change the session timer. If Keep Awake is active the countdown
    /// restarts from now; a value of 0 means "until turned off".
    func setKeepAwakeDuration(_ minutes: Int) {
        let allowed = Self.keepAwakeDurationOptions.contains(minutes) ? minutes : 0
        if keepAwakeDurationMinutes != allowed {
            keepAwakeDurationMinutes = allowed
        }
        if keepAwakeMode != .off {
            applyKeepAwakeEndDate(durationMinutes: allowed)
            keepAwakeTick = Date()
        }
    }

    private func engageKeepAwake(mode: KeepAwakeMode, durationMinutes: Int) {
        guard mode != .off else { return }
        if keepAwakeMode == mode, keepAwake.activeMode == mode {
            applyKeepAwakeEndDate(durationMinutes: durationMinutes)
            keepAwakeTick = Date()
            return
        }
        guard keepAwake.start(mode: mode) else {
            stopKeepAwakeTimers()
            keepAwakeMode = .off
            keepAwakeEndDate = nil
            keepAwakeNotice = "AppPolice could not prevent sleep on this Mac."
            keepAwakeTick = Date()
            return
        }
        keepAwakeMode = mode
        keepAwakeNotice = nil
        heatStrikeCount = 0
        applyKeepAwakeEndDate(durationMinutes: durationMinutes)
        startKeepAwakeTimers()
        keepAwakeTick = Date()
    }

    func stopKeepAwake(notice: String? = nil) {
        keepAwake.stop()
        keepAwakeMode = .off
        keepAwakeEndDate = nil
        stopKeepAwakeTimers()
        heatStrikeCount = 0
        keepAwakeNotice = notice
        keepAwakeTick = Date()
    }

    private func applyKeepAwakeEndDate(durationMinutes: Int) {
        if durationMinutes > 0 {
            keepAwakeEndDate = Date().addingTimeInterval(TimeInterval(durationMinutes * 60))
        } else {
            keepAwakeEndDate = nil
        }
        scheduleKeepAwakeEndTimer()
    }

    private func startKeepAwakeTimers() {
        stopKeepAwakeTimers()
        // While Keep Awake is active a 30 s tick updates the countdown and
        // checks the low-battery and battery-temperature safety limits.
        let tick = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            self?.handleKeepAwakeTick()
        }
        RunLoop.main.add(tick, forMode: .common)
        keepAwakeTickTimer = tick
    }

    private func stopKeepAwakeTimers() {
        keepAwakeTickTimer?.invalidate()
        keepAwakeTickTimer = nil
        keepAwakeEndTimer?.invalidate()
        keepAwakeEndTimer = nil
    }

    private func scheduleKeepAwakeEndTimer() {
        keepAwakeEndTimer?.invalidate()
        keepAwakeEndTimer = nil
        guard keepAwakeMode != .off, let end = keepAwakeEndDate else { return }
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            self?.stopKeepAwake(notice: "Keep Awake turned off when its timer ended.")
        }
        RunLoop.main.add(timer, forMode: .common)
        keepAwakeEndTimer = timer
    }

    private func handleKeepAwakeTick() {
        guard keepAwakeMode != .off else { return }
        keepAwakeTick = Date()
        if let end = keepAwakeEndDate, Date() >= end {
            stopKeepAwake(notice: "Keep Awake turned off when its timer ended.")
            return
        }
        // Refresh battery temperature / level, then check the safety limits.
        power.refreshBatteryDetails()
        applyPowerSnapshot()
        evaluateKeepAwakeSafety(checkHeat: true)
    }

    private func evaluateKeepAwakeLowBattery() {
        guard keepAwakeMode != .off,
              keepAwakeAutoOffLowBattery,
              isOnBattery,
              let percent = batteryPercent,
              percent <= keepAwakeLowBatteryPercent else { return }
        stopKeepAwake(notice: "Keep Awake turned off automatically — battery reached \(percent)%.")
    }

    /// Called from the 30 s tick while Keep Awake is active. Heat has to be
    /// seen on two consecutive checks (about a minute) so a brief spike does
    /// not end the session.
    private func evaluateKeepAwakeSafety(checkHeat: Bool) {
        guard keepAwakeMode != .off else { return }
        evaluateKeepAwakeLowBattery()
        guard keepAwakeMode != .off, checkHeat else { return }
        if keepAwakeAutoOffHeat, let temperature = batteryTemperatureC {
            if temperature >= Double(keepAwakeHeatThresholdC) {
                heatStrikeCount += 1
                if heatStrikeCount >= 2 {
                    stopKeepAwake(notice: String(
                        format: "Keep Awake turned off automatically — battery reached %.1f°C.",
                        temperature
                    ))
                }
            } else {
                heatStrikeCount = 0
            }
        } else {
            heatStrikeCount = 0
        }
    }

    /// "Until turned off" or a human-readable countdown, refreshed while the
    /// 30 s Keep Awake tick runs.
    var keepAwakeRemainingText: String {
        _ = keepAwakeTick
        guard keepAwakeMode != .off else { return "Off" }
        guard let end = keepAwakeEndDate else { return "until turned off" }
        let remaining = end.timeIntervalSinceNow
        if remaining <= 0 { return "ending now" }
        if remaining < 60 { return "less than a minute left" }
        let minutes = Int((remaining / 60).rounded(.up))
        if minutes < 60 { return "\(minutes) min left" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) hr left" : "\(hours) hr \(rest) min left"
    }

    /// One-line status for the dashboard banner and Settings.
    var keepAwakeDetailText: String {
        guard keepAwakeMode != .off else { return "Off" }
        return "\(keepAwakeMode.bannerSummary) · \(keepAwakeRemainingText)"
    }

    /// Engage Low Power Mode automatically on battery at or below the chosen
    /// level, and disengage it again when power is reconnected, the battery
    /// recovers or the option is switched off. A manual toggle is never
    /// overridden, and a manual "off" stays off until the battery recovers.
    private func evaluateAutoLowPower() {
        let shouldEngage: Bool
        if autoLowPowerOnBattery, let percent = batteryPercent {
            shouldEngage = isOnBattery && percent <= lowPowerThresholdPercent
        } else {
            shouldEngage = false
        }

        if shouldEngage {
            guard !autoLowPowerSuppressed else { return }
            if !lowPowerModeActive {
                autoLowPowerEngaged = true
                setLowPowerModeInternal(true, persist: false)
            }
        } else {
            if autoLowPowerSuppressed {
                autoLowPowerSuppressed = false
                defaults.set(false, forKey: Keys.autoLowPowerSuppressed)
            }
            if autoLowPowerEngaged && lowPowerModeActive {
                autoLowPowerEngaged = false
                setLowPowerModeInternal(false, persist: false)
            }
        }
    }

    // MARK: - Policies (Low Power Mode & background throttling)

    private struct PolicyTarget {
        let name: String
        let startTime: UInt64
        let limit: Double
    }

    /// Current policy cap per regular application, taking the strictest active
    /// policy. Only regular (Dock) applications are touched; system processes
    /// keep whatever limits the user saved for them.
    private func effectivePolicyTargets() -> [pid_t: PolicyTarget] {
        var targets: [pid_t: PolicyTarget] = [:]
        let front = lastActiveAppPID
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard pid > 0, pid != getpid(), app.activationPolicy == .regular else { continue }
            if let bundleID = app.bundleIdentifier, bundleID == myBundleIdentifier { continue }

            var cap: Double?
            if lowPowerModeActive { cap = lowPowerLimit }
            if throttleBackgroundApps, pid != front {
                let background = backgroundLimit
                cap = cap.map { min($0, background) } ?? background
            }
            guard let limit = cap else { continue }
            let name = app.localizedName ?? app.bundleIdentifier ?? "Process \(pid)"
            targets[pid] = PolicyTarget(name: name, startTime: sampler.startTime(for: pid), limit: limit)
        }
        return targets
    }

    /// Bring active limits in line with the active policies. Policy limits are
    /// never written to the saved limits; when a policy stops applying, the
    /// process gets its previous manual limit back (or is released).
    private func reconcilePolicies() {
        guard lowPowerModeActive || throttleBackgroundApps || !policyEntries.isEmpty else { return }
        let targets = effectivePolicyTargets()
        var limits = activeLimits
        var entries = policyEntries
        var limitsChanged = false
        var limiterTouched = false

        // 1) Release processes the policy no longer applies to.
        for (pid, entry) in entries where targets[pid] == nil {
            entries.removeValue(forKey: pid)
            guard var active = limits[pid], active.startTime == entry.startTime || entry.startTime == 0 else { continue }
            if entry.previousLimit > 0 {
                if active.limit != entry.previousLimit {
                    active.limit = entry.previousLimit
                    limits[pid] = active
                    proc_cpulim_set(pid, Float(entry.previousLimit))
                    limitsChanged = true
                    limiterTouched = true
                }
            } else {
                limits.removeValue(forKey: pid)
                proc_cpulim_set(pid, 0)
                limitsChanged = true
            }
        }

        // 2) Apply or refresh policy limits for current targets.
        for (pid, target) in targets {
            if var entry = entries[pid] {
                // Drop entries whose process start time no longer matches.
                if let active = limits[pid], entry.startTime != 0, active.startTime != 0, active.startTime != entry.startTime {
                    entries.removeValue(forKey: pid)
                } else {
                    let desired: Double
                    if entry.overridden {
                        desired = entry.previousLimit
                    } else {
                        desired = entry.previousLimit > 0 ? min(entry.previousLimit, target.limit) : target.limit
                    }
                    if desired > 0 {
                        if var active = limits[pid] {
                            if active.limit != desired {
                                active.limit = desired
                                if active.startTime == 0 { active.startTime = target.startTime }
                                limits[pid] = active
                                proc_cpulim_set(pid, Float(desired))
                                limitsChanged = true
                                limiterTouched = true
                            }
                        } else if entry.overridden {
                            // The user explicitly released this app while the
                            // policy is active: keep it released.
                            entries[pid] = entry
                        } else {
                            let start = target.startTime
                            limits[pid] = ActiveLimit(pid: pid, name: target.name, startTime: start, limit: desired)
                            proc_cpulim_set(pid, Float(desired))
                            entry.startTime = start
                            entries[pid] = entry
                            limitsChanged = true
                            limiterTouched = true
                        }
                    } else if limits.removeValue(forKey: pid) != nil {
                        proc_cpulim_set(pid, 0)
                        limitsChanged = true
                    }
                    continue
                }
            }

            // New policy target: remember the manual limit it had before.
            let existing = limits[pid]
            let start = existing?.startTime ?? target.startTime
            let previous = existing?.limit ?? 0
            let applied = previous > 0 ? min(previous, target.limit) : target.limit
            entries[pid] = PolicyEntry(previousLimit: previous, startTime: start, overridden: false)
            if var active = existing {
                if active.limit != applied {
                    active.limit = applied
                    limits[pid] = active
                    proc_cpulim_set(pid, Float(applied))
                    limitsChanged = true
                    limiterTouched = true
                }
            } else {
                limits[pid] = ActiveLimit(pid: pid, name: target.name, startTime: start, limit: applied)
                proc_cpulim_set(pid, Float(applied))
                limitsChanged = true
                limiterTouched = true
            }
        }

        policyEntries = entries
        if limitsChanged {
            activeLimits = limits
            if !processes.isEmpty {
                for index in processes.indices {
                    let newLimit = limits[processes[index].pid]?.limit ?? 0
                    if processes[index].limit != newLimit {
                        processes[index].limit = newLimit
                    }
                }
            }
        }
        if limits.isEmpty && allLimitsPaused {
            allLimitsPaused = false
        }
        if limiterTouched && !allLimitsPaused && !limits.isEmpty {
            ensureLimiterRunning()
        }
    }

    /// Track the most recently active regular application. Activations of
    /// accessory apps (including AppPolice itself) are ignored, so opening the
    /// dashboard never makes the user's frontmost app look like a background app.
    private func handleAppActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        guard app.activationPolicy == .regular, app.processIdentifier > 0 else { return }
        lastActiveAppPID = app.processIdentifier
        if throttleBackgroundApps {
            reconcilePolicies()
        }
    }

    private static func allowedLimit(_ value: Double, options: [Double], fallback: Double) -> Double {
        if options.contains(where: { abs($0 - value) < 0.0001 }) { return value }
        return fallback
    }

    // MARK: - Startup restore & workspace notifications

    private func restoreInitialLimits() {
        guard restoreApplicationLimits else { return }

        // Always scan every process (not just the ones currently visible) so
        // saved limits are restored even when system processes are hidden.
        let sampled = sampler.collect(includeSystem: true)
        sampler.resetBaselines()

        var limits = activeLimits
        var restored = false
        for process in sampled {
            guard let stored = savedLimits[process.name], stored > 0, limits[process.pid] == nil else { continue }
            proc_cpulim_set(process.pid, Float(stored))
            limits[process.pid] = ActiveLimit(
                pid: process.pid,
                name: process.name,
                startTime: process.startTime,
                limit: stored
            )
            restored = true
        }

        if restored {
            activeLimits = limits
            if !allLimitsPaused {
                ensureLimiterRunning()
            }
        }
    }

    private func handleAppLaunched(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let pid = app.processIdentifier
        guard pid > 0, pid != getpid() else { return }

        // Restore a saved limit for the new process, even when the dashboard
        // is open and even if the process is a background agent that is not
        // currently listed (system processes hidden).
        if restoreApplicationLimits,
           let name = app.localizedName ?? app.bundleIdentifier,
           let stored = savedLimits[name],
           stored > 0,
           activeLimits[pid] == nil {
            let start = sampler.startTime(for: pid)
            proc_cpulim_set(pid, Float(stored))
            var limits = activeLimits
            limits[pid] = ActiveLimit(pid: pid, name: name, startTime: start, limit: stored)
            activeLimits = limits
            if !allLimitsPaused {
                ensureLimiterRunning()
            }
        }

        if isMonitoring {
            refreshNow()
        } else {
            reconcilePolicies()
        }
    }

    private func handleAppTerminated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let pid = app.processIdentifier
        policyEntries.removeValue(forKey: pid)
        if lastActiveAppPID == pid {
            lastActiveAppPID = NSWorkspace.shared.frontmostApplication.flatMap {
                $0.activationPolicy == .regular ? $0.processIdentifier : nil
            }
        }

        if activeLimits[pid] != nil {
            proc_cpulim_set(pid, 0)
            var limits = activeLimits
            limits.removeValue(forKey: pid)
            activeLimits = limits
            if limits.isEmpty && allLimitsPaused {
                allLimitsPaused = false
            }
        }

        if isMonitoring {
            refreshNow()
        } else if throttleBackgroundApps || !policyEntries.isEmpty {
            reconcilePolicies()
        }
    }

    // MARK: - Helpers

    private static func loadSavedLimits(from defaults: UserDefaults) -> [String: Double] {
        guard let raw = defaults.dictionary(forKey: Keys.applicationLimits) else { return [:] }
        var result: [String: Double] = [:]
        for (name, value) in raw {
            if let number = value as? NSNumber {
                result[name] = number.doubleValue
            } else if let string = value as? String, let parsed = Double(string) {
                result[name] = parsed
            }
        }
        return result
    }
}
