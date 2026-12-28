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
                case .limiter:
                    limiterTab
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 540, height: 660)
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
                Image(systemName: batterySymbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(powerTint)
                    .frame(width: 32)
                    .accessibilityHidden(true)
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
        } header: {
            Text("Power")
        }

        Section {
            toggleRow(
                title: "Low Power Mode",
                isOn: Binding(
                    get: { model.lowPowerModeActive },
                    set: { model.setLowPowerMode($0) }
                ),
                caption: "Caps every open application, slows AppPolice's refresh rate and reduces limiter wakeups. Built in, so it works even on Macs that do not support macOS Low Power Mode."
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
                caption: "Switches Low Power Mode on when running on battery at or below the chosen level, and off again once power is reconnected or the battery recovers."
            )

            Picker("Battery level", selection: $model.lowPowerThresholdPercent) {
                ForEach(AppModel.lowPowerThresholdOptions, id: \.self) { value in
                    Text("\(value)%").tag(value)
                }
            }
            .pickerStyle(.segmented)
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

    private var batterySymbol: String {
        guard let percent = model.batteryPercent else { return "powerplug" }
        if model.isCharging { return "battery.100.bolt" }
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
        if model.systemLowPowerModeEnabled {
            parts.append("macOS Low Power Mode is on")
        }
        return parts.joined(separator: " · ")
    }
}

private enum PreferencesTab: String, CaseIterable, Identifiable {
    case general
    case battery
    case limiter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .battery: return "Battery"
        case .limiter: return "CPU Limiter"
        }
    }
}
