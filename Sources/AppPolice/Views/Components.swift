import SwiftUI

enum Theme {
    static let accent = Color.accentColor
    static let limitColor = Color.orange
    static let popoverWidth: CGFloat = 396
    static let popoverHeight: CGFloat = 584
}

struct SectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(.secondary)
            Text("\(count)")
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }
}

struct LimitBadge: View {
    let limit: Double
    let paused: Bool

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: paused ? "pause.fill" : "bolt.fill")
                .font(.system(size: 7.5, weight: .bold))
            Text(LimitScale.format(limit: limit))
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
        }
        .foregroundStyle(Color.orange)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            Capsule(style: .continuous)
                .fill(Color.orange.opacity(paused ? 0.10 : 0.16))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.75)
        )
        .fixedSize()
        .help(paused ? "Limit paused" : "CPU limited to \(LimitScale.format(limit: limit))")
    }
}

struct CPUIndicator: View {
    let cpu: Double

    private let barWidth: CGFloat = 46

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(String(format: "%.1f%%", cpu))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(color)
                    .frame(width: fillWidth)
            }
            .frame(width: barWidth, height: 4)
        }
        .frame(width: 58, alignment: .trailing)
        .help(String(format: "Currently using %.1f%% of one CPU core", cpu))
    }

    private var fillWidth: CGFloat {
        guard cpu > 0 else { return 0 }
        let fraction = min(max(cpu / 100.0, 0), 1)
        return max(2, barWidth * CGFloat(fraction))
    }

    private var color: Color {
        if cpu >= 100 { return .red }
        if cpu >= 50 { return .orange }
        return .green
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.secondary.opacity(0.8))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 270)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
