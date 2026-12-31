import SwiftUI

struct PreferencesView: View {
    @ObservedObject var model: AppModel
    @State private var tab: PreferencesTab
    @State private var showClearConfirmation = false

    init(model: AppModel) {
        self.model = model
        // Debug hook for UI verification; harmless in normal use.
        let requested = ProcessInfo.processInfo.environment["APPOLICE_DEBUG_PREFS_TAB"] ?? ""
        _tab = State(initialValue: PreferencesTab(rawValue: requested) ?? .general)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Settings section", selection: $tab) {
                ForEach(PreferencesTab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 8)

            Form {
                switch tab {
                case .general:
                    generalTab
                case .battery:
                    batteryTab
                case .keepAwake:
                    keepAwakeTab
                case .limiter:
                    limiterTab
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 540, height: 660)
        .onAppear {
            model.refreshBatteryDetails()
        }
        .alert("Clear all CPU limits?", isPresented: $showClearConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Clear All Limits", role: .destructive) {
                model.clearAllLimits()
            }
        } message: {
            Text("All active limits will be removed and limited processes will run at full speed again. Saved limits will also be deleted.")
        }
    }

    // MARK: - General

    @ViewBuilder
    private var generalTab: some View {
        Section {
            toggleRow(
                title: "Show system processes",
                isOn: $model.showSystemProcesses,
                caption: "List background processes and helper services alongside applications."
            )
            toggleRow(
                title: "Restore limits when apps launch",
                isOn: $model.restoreApplicationLimits,
                caption: "Automatically re-apply saved CPU limits when a matching app or process starts."
            )
            VStack(alignment: .leading, spacing: 3) {
                Toggle("Launch AppPolice at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)
                if let error = model.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Start AppPolice automatically when you log in to your Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text("General")
        }

        Section {
            Picker("Appearance", selection: $model.appearance) {
                ForEach(AppAppearance.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)

            Text("System follows your Mac's light or dark appearance. Light or Dark applies to AppPolice only, including the dashboard, Settings and About windows.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("Appearance")
        }

        Section {
            Picker("Sort processes by", selection: $model.sortKey) {
                ForEach(SortKey.allCases) { key in
                    Text(key.title).tag(key)
                }
            }
            .pickerStyle(.segmented)

            Picker("Order", selection: $model.orderAscending) {
                Text("Ascending").tag(true)
                Text("Descending").tag(false)
            }
            .pickerStyle(.segmented)

            Text("Switching to CPU Usage puts the busiest processes first automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("Sorting")
        }
    }

    // MARK: - Battery & efficiency

    @ViewBuilder
    private var batteryTab: some View {
        Section {
            HStack(spacing: 12) {
                batteryIndicator
                VStack(alignment: .leading, spacing: 2) {
                    Text(powerSummary)
                        .font(.system(size: 13, weight: .medium))
                    Text(powerDetail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if model.lowPowerModeActive {
                    Text("Low Power Mode On")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule(style: .continuous).fill(Color.orange.opacity(0.16)))
                        .fixedSize()
                }
            }
            .padding(.vertical, 2)

            if let tip = chargingTip {
                Label(tip, systemImage: "leaf.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Power")
        }

        Section {
            if model.batteryHealthPercent != nil || model.batteryCycleCount != nil {
                HStack(spacing: 14) {
                    healthRing
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Battery Health")
                            .font(.system(size: 13, weight: .semibold))
                        Text(healthSummary)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(healthTint)
                        if let detail = healthDetail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding(.vertical, 4)

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), alignment: .leading),
                        GridItem(.flexible(), alignment: .leading)
                    ],
                    alignment: .leading,
                    spacing: 12
                ) {
                    if let cycles = model.batteryCycleCount {
                        BatteryStatTile(
                            label: "Cycle count",
                            value: "\(cycles)",
                            detail: model.batteryRatedCycleCount.map { "rated to \($0.formatted())" }
                        )
                    }
                    if let temperature = model.batteryTemperatureC {
                        BatteryStatTile(
                            label: "Battery temperature",
                            value: String(format: "%.1f °C", temperature),
                            detail: temperature >= 45 ? "Hot" : (temperature >= 40 ? "Warm" : "Normal")
                        )
                    }
                    if let full = model.batteryFullChargeCapacity {
                        BatteryStatTile(
                            label: "Full charge capacity",
                            value: "\(full.formatted()) mAh"
                        )
                    }
                    if let design = model.batteryDesignCapacity {
                        BatteryStatTile(
                            label: "Design capacity",
                            value: "\(design.formatted()) mAh"
                        )
                    }
                    if let power = powerDrawText {
                        BatteryStatTile(label: "Power draw", value: power)
                    }
                    if let condition = model.batteryCondition {
                        BatteryStatTile(
                            label: "Condition",
                            value: condition,
                            valueTint: condition == "Service Recommended" ? .orange : nil
                        )
                    }
                    if let adapter = model.adapterWatts {
                        BatteryStatTile(label: "Power adapter", value: "\(adapter) W")
                    }
                }
                .padding(.vertical, 4)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "battery.0")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                    Text("No battery detected. Battery health is available on MacBooks.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("Battery Health")
        } footer: {
            Text("Battery health compares the current full charge capacity with the original design capacity. Apple recommends service when health falls below 80%. Readings come straight from the battery controller in the I/O Registry.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        Section {
            toggleRow(
                title: "Low Power Mode",
                isOn: Binding(
                    get: { model.lowPowerModeActive },
                    set: { model.setLowPowerMode($0) }
                ),
                caption: "Caps every open application, slows refresh and reduces limiter wakeups. Works on every Mac with no admin rights. Turning it off releases every policed app, stops background throttling and clears saved limits."
            )

            Picker("Application limit", selection: $model.lowPowerLimit) {
                ForEach(AppModel.lowPowerLimitOptions, id: \.self) { value in
                    Text("\(LimitScale.percent(fromLimit: value))%").tag(value)
                }
            }
            .pickerStyle(.segmented)

            Text("Each application is capped at this share of one CPU core. System processes keep their saved limits.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            toggleRow(
                title: "Turn on automatically on battery",
                isOn: $model.autoLowPowerOnBattery,
                caption: "Switches Low Power Mode on when running on battery at or below the chosen level, and off again once power is reconnected or the battery recovers. Pick a high level such as 90% or 95% to stay in Low Power Mode for almost the whole time you are unplugged."
            )

            Picker("Turn on at or below", selection: $model.lowPowerThresholdPercent) {
                ForEach(AppModel.lowPowerThresholdOptions, id: \.self) { value in
                    Text("\(value)% battery").tag(value)
                }
            }
            .pickerStyle(.menu)
            .disabled(!model.autoLowPowerOnBattery)
            .opacity(model.autoLowPowerOnBattery ? 1 : 0.5)
        } header: {
            Text("Low Power Mode")
        } footer: {
            Text("Low Power Mode is a software cap inside AppPolice: it needs no administrator rights and works on every Mac. If you change an app's limit manually, your choice wins until the mode is toggled again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        Section {
            toggleRow(
                title: "Throttle apps in the background",
                isOn: $model.throttleBackgroundApps,
                caption: "Whenever an app is not frontmost, cap it at the background limit. The frontmost app always runs unthrottled, and switching apps takes effect instantly in both directions."
            )

            Picker("Background limit", selection: $model.backgroundLimit) {
                ForEach(AppModel.backgroundLimitOptions, id: \.self) { value in
                    Text("\(LimitScale.percent(fromLimit: value))%").tag(value)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!model.throttleBackgroundApps)
            .opacity(model.throttleBackgroundApps ? 1 : 0.5)

            Text("Fully event-driven: AppPolice reacts to app switches without polling, and automatic limits are never saved over your own.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("Background Apps")
        }

        Section {
            toggleRow(
                title: "Show battery percentage in the menu bar",
                isOn: $model.showBatteryInMenuBar,
                caption: "Displays the current battery level next to the AppPolice shield. Hidden automatically on Macs without a battery."
            )
        } header: {
            Text("Menu Bar")
        }
    }

    // MARK: - Keep Awake

    @ViewBuilder
    private var keepAwakeTab: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: model.keepAwakeMode == .off ? "cup.and.saucer" : "cup.and.saucer.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(model.keepAwakeMode == .off ? Color.secondary : Color.accentColor)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(keepAwakeStatusTitle)
                        .font(.system(size: 13, weight: .medium))
                    Text(keepAwakeStatusDetail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if model.keepAwakeMode != .off {
                    Text("Active")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.16)))
                        .fixedSize()
                }
            }
            .padding(.vertical, 2)

            if let notice = model.keepAwakeNotice {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Status")
        }

        Section {
            Picker("Keep Awake mode", selection: Binding(
                get: { model.keepAwakeMode },
                set: { model.setKeepAwakeMode($0) }
            )) {
                ForEach(KeepAwakeMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(model.keepAwakeMode.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Turn off after", selection: Binding(
                get: { model.keepAwakeDurationMinutes },
                set: { model.setKeepAwakeDuration($0) }
            )) {
                ForEach(AppModel.keepAwakeDurationOptions, id: \.self) { minutes in
                    Text(AppModel.keepAwakeDurationShortTitle(minutes)).tag(minutes)
                }
            }
            .pickerStyle(.segmented)

            Text("Timed sessions switch Keep Awake off automatically when the timer ends. Choosing a new duration while it is active restarts the countdown from now.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("Mode & Timer")
        } footer: {
            Text("Screen keeps the display and the Mac awake. Mac keeps the Mac awake while the display can sleep. Closing the lid still sleeps the Mac, and keeping the screen on drains the battery faster.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        Section {
            toggleRow(
                title: "Turn off when the battery is low",
                isOn: $model.keepAwakeAutoOffLowBattery,
                caption: "Ends Keep Awake as soon as you are on battery at or below the chosen level."
            )

            Picker("Low battery level", selection: $model.keepAwakeLowBatteryPercent) {
                ForEach(AppModel.keepAwakeLowBatteryOptions, id: \.self) { value in
                    Text("\(value)%").tag(value)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!model.keepAwakeAutoOffLowBattery)
            .opacity(model.keepAwakeAutoOffLowBattery ? 1 : 0.5)

            toggleRow(
                title: "Turn off when the battery is hot",
                isOn: $model.keepAwakeAutoOffHeat,
                caption: "Ends Keep Awake when the battery temperature stays at or above the chosen limit for two checks in a row (about a minute)."
            )

            Picker("Temperature limit", selection: $model.keepAwakeHeatThresholdC) {
                ForEach(AppModel.keepAwakeHeatOptions, id: \.self) { value in
                    Text("\(value) °C").tag(value)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!model.keepAwakeAutoOffHeat)
            .opacity(model.keepAwakeAutoOffHeat ? 1 : 0.5)
        } header: {
            Text("Safety Auto-Off")
        } footer: {
            Text("A built-in safety net: while Keep Awake is on, AppPolice checks the battery every 30 seconds and switches Keep Awake off if the battery drops to the chosen level or runs too hot. The heat check uses the battery's own temperature sensor and is skipped on Macs without a battery.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - CPU limiter

    @ViewBuilder
    private var limiterTab: some View {
        Section {
            Picker("Quick limit", selection: $model.quickLimit) {
                ForEach(AppModel.quickLimitOptions, id: \.self) { value in
                    Text("\(LimitScale.percent(fromLimit: value))%").tag(value)
                }
            }
            .pickerStyle(.segmented)

            Text("Applied by the Police button attached to each process and by the Police All button.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Limiter interval", selection: $model.limiterIntervalMs) {
                ForEach(model.limiterIntervalOptions, id: \.self) { milliseconds in
                    Text("\(milliseconds) ms").tag(milliseconds)
                }
            }
            .pickerStyle(.segmented)

            Text("How often limited processes are checked. Lower values react faster; higher values use less CPU. Low Power Mode stretches this to at least 50 ms to reduce wakeups.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("CPU limits")
                    Text("\(model.savedLimits.count) saved · \(model.activeLimits.count) active")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Clear All Limits…", role: .destructive) {
                    showClearConfirmation = true
                }
                .disabled(model.savedLimits.isEmpty && model.activeLimits.isEmpty)
            }
            .padding(.vertical, 2)
        } header: {
            Text("CPU Limiter")
        } footer: {
            Text("AppPolice runs entirely on your Mac. Saved limits are restored only when “Restore limits when apps launch” is enabled. CPU usage is only sampled while the dashboard is open, and the limiter sleeps whenever no limits are active.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func toggleRow(title: String, isOn: Binding<Bool>, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }

    /// Battery glyph that follows the real charge level, with a bolt overlay
    /// while charging so the icon never looks full just because it is plugged in.
    private var batteryIndicator: some View {
        ZStack {
            Image(systemName: batterySymbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(powerTint)
            if model.isCharging, model.batteryPercent != nil {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 8, weight: .black))
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
            }
        }
        .frame(width: 32)
        .accessibilityHidden(true)
    }

    private var batterySymbol: String {
        guard let percent = model.batteryPercent else { return "powerplug" }
        switch percent {
        case 88...: return "battery.100"
        case 63...: return "battery.75"
        case 38...: return "battery.50"
        case 13...: return "battery.25"
        default: return "battery.0"
        }
    }

    private var powerTint: Color {
        if model.isOnBattery {
            if let percent = model.batteryPercent, percent <= 20 { return .red }
            return .orange
        }
        return .green
    }

    private var powerSummary: String {
        guard let percent = model.batteryPercent else { return "No battery detected" }
        if model.isCharging { return "Charging · \(percent)%" }
        if model.isOnBattery { return "On battery · \(percent)%" }
        return "Plugged in · \(percent)%"
    }

    private var powerDetail: String {
        guard model.batteryPercent != nil else {
            return "Running on AC power. Low Power Mode still works as a software cap."
        }
        var parts: [String] = []
        if model.isCharging {
            parts.append("Charging")
        } else if model.isOnBattery {
            parts.append("Discharging")
        } else {
            parts.append("Running on AC power")
        }
        if let minutes = model.batteryMinutesRemaining {
            let hours = minutes / 60
            let mins = minutes % 60
            let time = hours > 0 ? "\(hours)h \(mins)m" : "\(mins)m"
            parts.append(model.isCharging ? "\(time) until full" : "\(time) remaining")
        }
        if let watts = model.batteryPowerWatts {
            if watts > 0.05 {
                parts.append(String(format: "charging at %.1f W", watts))
            } else if watts < -0.05 {
                parts.append(String(format: "%.1f W draw", abs(watts)))
            }
        }
        if model.systemLowPowerModeEnabled {
            parts.append("macOS Low Power Mode is on")
        }
        return parts.joined(separator: " · ")
    }

    private var chargingTip: String? {
        guard let percent = model.batteryPercent, !model.isOnBattery, percent >= 90 else { return nil }
        return "Keeping the battery above 90% on the charger adds wear — unplug when convenient to extend battery life."
    }

    private var healthTint: Color {
        guard let health = model.batteryHealthPercent else { return .secondary }
        if health >= 80 { return .green }
        if health >= 60 { return .orange }
        return .red
    }

    private var healthSummary: String {
        guard let health = model.batteryHealthPercent else { return "Battery present" }
        let condition = model.batteryCondition ?? (health >= 80 ? "Normal" : "Service Recommended")
        return "\(health)% · \(condition)"
    }

    private var healthDetail: String? {
        guard let health = model.batteryHealthPercent else { return nil }
        if health < 80 {
            return "Capacity has dropped below 80% of the original design. Consider battery service."
        }
        return "Full charge capacity is \(health)% of the original design capacity."
    }

    private var healthRing: some View {
        let health = model.batteryHealthPercent ?? 0
        let fraction = min(max(Double(health) / 100.0, 0), 1)
        return ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: 6)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(healthTint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(health)%")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(width: 58, height: 58)
        .accessibilityLabel("Battery health \(health) percent")
    }

    private var powerDrawText: String? {
        if let watts = model.batteryPowerWatts, abs(watts) >= 0.05 {
            return String(format: "%.1f W", abs(watts))
        }
        if let watts = model.batterySystemPowerWatts, watts > 0.05 {
            return String(format: "%.1f W", watts)
        }
        return nil
    }

    private var keepAwakeStatusTitle: String {
        switch model.keepAwakeMode {
        case .off: return "Keep Awake is off"
        case .screen: return "Screen stays on"
        case .mac: return "Mac stays awake"
        }
    }

    private var keepAwakeStatusDetail: String {
        guard model.keepAwakeMode != .off else {
            return "Your Mac follows its normal sleep settings. Choose a mode below to keep the screen or the Mac awake."
        }
        return model.keepAwakeDetailText
    }
}

private struct BatteryStatTile: View {
    let label: String
    let value: String
    var detail: String? = nil
    var valueTint: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(valueTint ?? Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private enum PreferencesTab: String, CaseIterable, Identifiable {
    case general
    case battery
    case keepAwake = "keepawake"
    case limiter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .battery: return "Battery"
        case .keepAwake: return "Keep Awake"
        case .limiter: return "CPU Limiter"
        }
    }
}
