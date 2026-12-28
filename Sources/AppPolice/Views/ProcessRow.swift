import SwiftUI

struct ProcessRow: View {
    let item: ProcessItem
    let isExpanded: Bool
    let cores: Int
    @ObservedObject var model: AppModel
    let onToggle: () -> Void
    let onTogglePolice: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 0) {
            rowContent

            if isExpanded {
                ProcessInspectorView(item: item, cores: cores, model: model)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(fillColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isExpanded ? Theme.accent.opacity(0.28) : Color.clear, lineWidth: 1)
        )
        .onHover { hovering in
            isHovering = hovering
        }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }

    private var rowContent: some View {
        HStack(spacing: 6) {
            Button(action: onToggle) {
                HStack(spacing: 9) {
                    Image(nsImage: item.icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 26, height: 26)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 6) {
                            Text(item.name)
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if item.isLimited {
                                LimitBadge(limit: item.limit, paused: model.allLimitsPaused)
                            }
                        }
                        Text("PID \(item.pid)")
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 2)

                    CPUIndicator(cpu: item.cpu)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            QuickPoliceButton(
                name: item.name,
                isLimited: item.isLimited,
                quickLimit: model.quickLimit,
                action: onTogglePolice
            )

            Button(action: onToggle) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 11, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Hide CPU limit controls" : "Show CPU limit controls")
            .accessibilityLabel(isExpanded ? "Collapse process details" : "Expand process details")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private var fillColor: Color {
        if isExpanded { return Color.primary.opacity(0.075) }
        if isHovering { return Color.primary.opacity(0.055) }
        return Color.clear
    }
}

struct ProcessInspectorView: View {
    let item: ProcessItem
    let cores: Int
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider().opacity(0.5)

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("CPU LIMIT")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                    Text(detailLine)
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(LimitScale.format(limit: item.limit))
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(item.limit > 0 ? Theme.limitColor : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            VStack(spacing: 5) {
                Slider(value: sliderBinding, in: 0...LimitScale.sliderMax) { editing in
                    if !editing {
                        model.commitLimit(for: item)
                    }
                }
                .tint(item.limit > 0 ? Theme.limitColor : Theme.accent)
                .controlSize(.regular)
                .accessibilityLabel("CPU limit")

                HStack {
                    Text("1%")
                    Spacer()
                    Text("100%")
                    Spacer()
                    Text("\(cores * 100)%")
                }
                .font(.system(size: 9.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 7)
            }

            HStack(spacing: 5) {
                ForEach(presets, id: \.self) { preset in
                    PresetChip(
                        title: preset == 0 ? "No Limit" : "\(LimitScale.percent(fromLimit: preset))%",
                        isSelected: isSelected(preset),
                        action: { model.setLimit(preset, for: item) }
                    )
                }
                Spacer(minLength: 0)
            }

            Text(hintText)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var detailLine: String {
        let live = String(format: "%.1f%%", item.cpu)
        return "\(model.currentUser) · \(cores) \(cores == 1 ? "core" : "cores") · now \(live)"
    }

    private var sliderBinding: Binding<Double> {
        Binding(
            get: { LimitScale.sliderValue(fromLimit: item.limit, cores: cores) },
            set: { raw in
                let newLimit = LimitScale.limit(fromSlider: raw, cores: cores)
                model.setLimit(newLimit, for: item, persist: false)
            }
        )
    }

    private var presets: [Double] {
        var values: [Double] = [0, 0.10, 0.25, 0.50, 1.0]
        if cores >= 3 {
            values.append(2.0)
        }
        return values
    }

    private func isSelected(_ preset: Double) -> Bool {
        if preset == 0 { return item.limit <= 0 }
        return item.limit > 0 && abs(item.limit - preset) < 0.0005
    }

    private var hintText: String {
        if cores <= 1 {
            return "100% allows the process to use the whole CPU core. Lower values throttle it."
        }
        return "100% = one full CPU core. Higher limits spread across all \(cores) cores (up to \(cores * 100)%)."
    }
}

/// Compact one-click action attached to every process row.
private struct QuickPoliceButton: View {
    let name: String
    let isLimited: Bool
    let quickLimit: Double
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: isLimited ? "shield.fill" : "shield.lefthalf.filled")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(isLimited ? "Release" : "Police")
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(isHovering ? 0.25 : 0.13))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(tint.opacity(0.30), lineWidth: 0.75)
            )
            .contentShape(Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .animation(.easeOut(duration: 0.1), value: isHovering)
        .help(helpText)
        .accessibilityLabel(isLimited ? "Release CPU limit for \(name)" : "Police \(name)")
    }

    private var tint: Color {
        isLimited ? Theme.limitColor : Theme.accent
    }

    private var helpText: String {
        if isLimited {
            return "Release \(name) — remove its CPU limit"
        }
        return "Police \(name) — limit CPU to \(LimitScale.percent(fromLimit: quickLimit))%"
    }
}

private struct PresetChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? Theme.limitColor.opacity(0.22) : Color.primary.opacity(isHovering ? 0.11 : 0.065))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(isSelected ? Theme.limitColor.opacity(0.6) : Color.clear, lineWidth: 1)
                )
                .foregroundStyle(isSelected ? Theme.limitColor : Color.primary)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .animation(.easeOut(duration: 0.1), value: isHovering)
    }
}
