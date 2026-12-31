import SwiftUI

struct DashboardView: View {
    @ObservedObject var model: AppModel

    let onOpenPreferences: () -> Void
    let onOpenAbout: () -> Void
    let onQuit: () -> Void
    let onClose: () -> Void

    @State private var searchText = ""
    @State private var limitedOnly = false
    @State private var expandedPID: pid_t?
    @State private var didApplyDebugExpansion = false
    @State private var bulkRequest: BulkRequest?
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header

            if model.allLimitsPaused {
                pausedBanner
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if model.lowPowerModeActive {
                lowPowerBanner
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if model.keepAwakeMode != .off {
                keepAwakeBanner
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            searchBar

            Divider().opacity(0.5)

            content

            Divider().opacity(0.5)

            footer
        }
        .frame(width: Theme.popoverWidth, height: Theme.popoverHeight)
        .background(Color.clear)
        .animation(.easeInOut(duration: 0.18), value: model.allLimitsPaused)
        .animation(.easeInOut(duration: 0.18), value: model.lowPowerModeActive)
        .animation(.easeInOut(duration: 0.18), value: model.keepAwakeMode)
        .onAppear {
            DispatchQueue.main.async {
                searchFocused = true
            }
        }
        .onExitCommand {
            if !searchText.isEmpty {
                searchText = ""
            } else {
                onClose()
            }
        }
        .alert(item: $bulkRequest) { request in
            alert(for: request)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 6) {
            // The original AppPolice shield icon.
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 38, height: 38)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text("AppPolice")
                    .font(.system(size: 15, weight: .semibold))
                Text(statusSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            policeAllButton
            keepAwakeButton
            lowPowerButton
            pauseButton
            overflowMenu
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var policeAllButton: some View {
        let items = filteredProcesses
        let allLimited = !items.isEmpty && items.allSatisfy { $0.isLimited }
        let tint: Color = allLimited ? .orange : Theme.accent
        let title = allLimited ? "Release All" : "Police All"
        let icon = allLimited ? "shield.slash.fill" : "shield.lefthalf.filled"
        let percent = LimitScale.percent(fromLimit: model.quickLimit)
        let help = allLimited
            ? "Remove CPU limits from all \(items.count) listed processes"
            : "Police all listed processes — limit CPU to \(percent)%"

        return Button {
            requestBulkAction(allLimited: allLimited)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(tint.opacity(0.14))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(tint.opacity(0.28), lineWidth: 0.75)
            )
            .contentShape(Rectangle())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .disabled(items.isEmpty)
        .opacity(items.isEmpty ? 0.35 : 1)
        .help(help)
        .accessibilityLabel(title)
    }

    private var keepAwakeButton: some View {
        let active = model.keepAwakeMode != .off
        return Button {
            model.toggleKeepAwake()
        } label: {
            Image(systemName: active ? "cup.and.saucer.fill" : "cup.and.saucer")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? Color.accentColor : Color.primary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(active
              ? "Turn off Keep Awake (\(model.keepAwakeMode.title))"
              : "Keep screen awake — the display and Mac stay on until you turn it off")
        .accessibilityLabel(active ? "Turn off Keep Awake" : "Keep screen awake")
    }

    private var lowPowerButton: some View {
        let active = model.lowPowerModeActive
        return Button {
            model.toggleLowPowerMode()
        } label: {
            Image(systemName: active ? "bolt.fill" : "bolt")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(active ? Color.orange : Color.primary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? Color.orange.opacity(0.18) : Color.primary.opacity(0.06))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(active
              ? "Turn off Low Power Mode"
              : "Turn on Low Power Mode — cap apps at \(LimitScale.percent(fromLimit: model.lowPowerLimit))% to save battery")
        .accessibilityLabel(active ? "Turn off Low Power Mode" : "Turn on Low Power Mode")
    }

    private var pauseButton: some View {
        Button {
            model.toggleAllLimitsPaused()
        } label: {
            Image(systemName: model.allLimitsPaused ? "play.fill" : "pause.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(model.allLimitsPaused ? Color.orange : Color.primary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(model.allLimitsPaused ? Color.orange.opacity(0.16) : Color.primary.opacity(0.06))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.activeLimits.isEmpty)
        .opacity(model.activeLimits.isEmpty ? 0.35 : 1)
        .help(model.allLimitsPaused ? "Resume all limits" : "Pause all limits")
        .accessibilityLabel(model.allLimitsPaused ? "Resume all limits" : "Pause all limits")
    }

    private var overflowMenu: some View {
        Menu {
            Button(model.lowPowerModeActive ? "Turn Off Low Power Mode" : "Turn On Low Power Mode") {
                model.toggleLowPowerMode()
            }
            Button(model.allLimitsPaused ? "Resume All Limits" : "Pause All Limits") {
                model.toggleAllLimitsPaused()
            }
            .disabled(model.activeLimits.isEmpty)
            Divider()
            Picker("Keep Awake", selection: Binding(
                get: { model.keepAwakeMode },
                set: { model.setKeepAwakeMode($0) }
            )) {
                ForEach(KeepAwakeMode.allCases) { mode in
                    Text(keepAwakeMenuTitle(mode)).tag(mode)
                }
            }
            Picker("Turn Off After", selection: Binding(
                get: { model.keepAwakeDurationMinutes },
                set: { model.setKeepAwakeDuration($0) }
            )) {
                ForEach(AppModel.keepAwakeDurationOptions, id: \.self) { minutes in
                    Text(AppModel.keepAwakeDurationTitle(minutes)).tag(minutes)
                }
            }
            Divider()
            Picker("Appearance", selection: $model.appearance) {
                ForEach(AppAppearance.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            Divider()
            Button("Preferences…") { onOpenPreferences() }
            Button("About AppPolice") { onOpenAbout() }
            Divider()
            Button("Quit AppPolice") { onQuit() }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("More options")
        .help("More options")
    }

    private var pausedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)
            Text("All limits are paused")
                .font(.system(size: 12, weight: .medium))
            Spacer(minLength: 4)
            Button("Resume") {
                model.setAllLimitsPaused(false)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(.orange)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.25), lineWidth: 0.75)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private var lowPowerBanner: some View {
        let percent = LimitScale.percent(fromLimit: model.lowPowerLimit)
        return HStack(spacing: 8) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 0) {
                Text("Low Power Mode")
                    .font(.system(size: 12, weight: .semibold))
                Text("Apps capped at \(percent)% · slower refresh")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Turn Off") {
                model.setLowPowerMode(false)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(.orange)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.25), lineWidth: 0.75)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private var keepAwakeBanner: some View {
        let tint = Color.accentColor
        return HStack(spacing: 8) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 0) {
                Text("Keep Awake · \(model.keepAwakeMode.title)")
                    .font(.system(size: 12, weight: .semibold))
                Text(model.keepAwakeDetailText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Turn Off") {
                model.setKeepAwakeMode(.off)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(tint)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(tint.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(tint.opacity(0.28), lineWidth: 0.75)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func keepAwakeMenuTitle(_ mode: KeepAwakeMode) -> String {
        switch mode {
        case .off: return "Off"
        case .screen: return "Screen — display stays on"
        case .mac: return "Mac — display may sleep"
        }
    }

    // MARK: - Search, filter & sort

    private var searchBar: some View {
        HStack(spacing: 7) {
            searchField
            limitedFilterButton
            sortMenu
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Search apps and processes", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($searchFocused)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(searchFocused ? Theme.accent.opacity(0.55) : Color.clear, lineWidth: 1.5)
        )
    }

    private var limitedFilterButton: some View {
        Button {
            limitedOnly.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 10, weight: .bold))
                Text("\(limitedCount)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(limitedOnly ? Theme.limitColor : Color.secondary)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(limitedOnly ? Theme.limitColor.opacity(0.18) : Color.primary.opacity(0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(limitedOnly ? Theme.limitColor.opacity(0.5) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(limitedOnly ? "Showing limited processes only" : "Show only limited processes")
        .accessibilityLabel("Show only limited processes")
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort By", selection: $model.sortKey) {
                ForEach(SortKey.allCases) { key in
                    Text(key.title).tag(key)
                }
            }
            Picker("Order", selection: $model.orderAscending) {
                Text("Ascending").tag(true)
                Text("Descending").tag(false)
            }
            Divider()
            Toggle("Show System Processes", isOn: $model.showSystemProcesses)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 32, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.065))
                )
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort and filter options")
        .accessibilityLabel("Sort and filter options")
    }

    // MARK: - List

    @ViewBuilder
    private var content: some View {
        let items = filteredProcesses
        if items.isEmpty {
            emptyState
        } else {
            let applications = items.filter { $0.kind == .application }
            let systemProcesses = items.filter { $0.kind == .system }
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 3) {
                        if !applications.isEmpty {
                            SectionHeader(title: "Applications", count: applications.count)
                            ForEach(applications) { item in
                                row(for: item, proxy: proxy)
                            }
                        }
                        if !systemProcesses.isEmpty {
                            SectionHeader(title: "System Processes", count: systemProcesses.count)
                            ForEach(systemProcesses) { item in
                                row(for: item, proxy: proxy)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear {
                    applyDebugExpansionIfNeeded(proxy: proxy)
                }
                .onChange(of: model.processes.count) { _ in
                    applyDebugExpansionIfNeeded(proxy: proxy)
                }
            }
        }
    }

    private func row(for item: ProcessItem, proxy: ScrollViewProxy) -> some View {
        ProcessRow(
            item: item,
            isExpanded: expandedPID == item.pid,
            cores: model.cores,
            model: model,
            onToggle: {
                toggleExpansion(for: item.pid, proxy: proxy)
            },
            onTogglePolice: {
                model.togglePolice(for: item)
            }
        )
        .id(item.pid)
    }

    /// Expand or collapse a row. When expanding, scroll just enough so the
    /// whole inspector stays visible inside the popover.
    private func toggleExpansion(for pid: pid_t, proxy: ScrollViewProxy) {
        if expandedPID == pid {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                expandedPID = nil
            }
            return
        }

        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            expandedPID = pid
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            guard expandedPID == pid else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                proxy.scrollTo(pid, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            EmptyStateView(
                icon: "magnifyingglass",
                title: "No Matches",
                message: "No applications or processes match “\(query)”."
            )
        } else if limitedOnly {
            EmptyStateView(
                icon: "bolt.slash",
                title: "No Limits Active",
                message: "Select a process and choose a CPU limit to throttle it."
            )
        } else {
            EmptyStateView(
                icon: "list.bullet",
                title: "No Processes",
                message: "There are no running applications to show."
            )
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 6, height: 6)
            Text(footerStatus)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text("AppPolice \(appVersion)")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Derived state

    private var filteredProcesses: [ProcessItem] {
        var items = model.processes

        if limitedOnly {
            items = items.filter { $0.isLimited }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            items = items.filter { item in
                item.name.localizedCaseInsensitiveContains(query) || String(item.pid).contains(query)
            }
        }

        let ascending = model.orderAscending
        switch model.sortKey {
        case .name:
            items.sort { a, b in
                let result = a.name.localizedCaseInsensitiveCompare(b.name)
                if result == .orderedSame { return a.pid < b.pid }
                return ascending ? result == .orderedAscending : result == .orderedDescending
            }
        case .pid:
            items.sort { a, b in
                ascending ? a.pid < b.pid : a.pid > b.pid
            }
        case .cpu:
            items.sort { a, b in
                if a.cpu == b.cpu { return a.pid < b.pid }
                return ascending ? a.cpu < b.cpu : a.cpu > b.cpu
            }
        }
        return items
    }

    private var limitedCount: Int {
        model.processes.filter { $0.isLimited }.count
    }

    /// Short "2.1" style version for the footer.
    private var appVersion: String {
        let full = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.3.0"
        return full.split(separator: ".").prefix(2).joined(separator: ".")
    }

    private var statusSummary: String {
        let count = model.activeLimits.count
        if count == 0 { return "No limits active" }
        if model.allLimitsPaused {
            return "\(count) limit\(count == 1 ? "" : "s") paused"
        }
        return "\(count) limit\(count == 1 ? "" : "s") active"
    }

    private var footerStatus: String {
        if model.allLimitsPaused { return "All limits paused" }
        let count = model.activeLimits.count
        if model.lowPowerModeActive {
            return count == 0 ? "Low Power Mode" : "Low Power · \(count) limit\(count == 1 ? "" : "s") active"
        }
        return count == 0 ? "No limits active" : "\(count) limit\(count == 1 ? "" : "s") active"
    }

    private var statusDotColor: Color {
        if model.allLimitsPaused { return .orange }
        if model.lowPowerModeActive { return .yellow }
        return model.activeLimits.isEmpty ? Color.secondary.opacity(0.5) : .green
    }

    // MARK: - Bulk police / release

    /// One master action for the currently listed processes. If everything
    /// listed is already limited, the button turns into "Release All".
    private func requestBulkAction(allLimited: Bool) {
        let items = filteredProcesses
        if allLimited {
            let targets = items.filter { $0.isLimited }
            guard !targets.isEmpty else { return }
            if targets.count > 12 {
                bulkRequest = BulkRequest(kind: .release, targets: targets, quickLimit: model.quickLimit)
            } else {
                model.releaseAll(targets)
            }
        } else {
            let targets = items.filter { !$0.isLimited }
            guard !targets.isEmpty else { return }
            if targets.count > 12 {
                bulkRequest = BulkRequest(kind: .police, targets: targets, quickLimit: model.quickLimit)
            } else {
                model.policeAll(targets)
            }
        }
    }

    private func alert(for request: BulkRequest) -> Alert {
        let count = request.targets.count
        switch request.kind {
        case .police:
            let percent = LimitScale.percent(fromLimit: request.quickLimit)
            let apps = request.targets.filter { $0.kind == .application }.count
            let system = count - apps
            var message = "Set a \(percent)% CPU limit on \(count) listed processes"
            if system > 0 {
                message += " (\(apps) applications and \(system) system processes)"
                message += ". Limiting many system processes can make macOS less responsive."
            } else {
                message += " (\(apps) applications)."
            }
            return Alert(
                title: Text("Police \(count) processes?"),
                message: Text(message),
                primaryButton: .default(Text("Police All")) {
                    model.policeAll(request.targets)
                },
                secondaryButton: .cancel()
            )
        case .release:
            return Alert(
                title: Text("Release \(count) processes?"),
                message: Text("Remove the CPU limits from all listed processes and delete their saved limits."),
                primaryButton: .destructive(Text("Release All")) {
                    model.releaseAll(request.targets)
                },
                secondaryButton: .cancel()
            )
        }
    }

    // MARK: - Debug helper

    /// When `APPOLICE_EXPAND_FIRST=1` is set in the environment, expand the
    /// first row automatically. Used for automated UI screenshots.
    private func applyDebugExpansionIfNeeded(proxy: ScrollViewProxy) {
        guard !didApplyDebugExpansion,
              ProcessInfo.processInfo.environment["APPOLICE_EXPAND_FIRST"] == "1",
              expandedPID == nil else { return }
        let items = filteredProcesses
        guard let first = items.first(where: { $0.kind == .application }) ?? items.first else { return }
        didApplyDebugExpansion = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard expandedPID == nil,
                  filteredProcesses.contains(where: { $0.pid == first.pid }) else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                expandedPID = first.pid
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(first.pid, anchor: .center)
                }
            }
        }
    }
}

/// A pending bulk action that needs confirmation (e.g. limiting all 350+
/// visible processes when system processes are shown).
private struct BulkRequest: Identifiable {
    enum Kind {
        case police
        case release
    }

    let id = UUID()
    let kind: Kind
    let targets: [ProcessItem]
    let quickLimit: Double
}
