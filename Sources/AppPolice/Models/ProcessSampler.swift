import AppKit
import UniformTypeIdentifiers
import PoliceCore

/// One process with freshly sampled CPU usage.
struct SampledProcess {
    let pid: pid_t
    let name: String
    let kind: ProcessKind
    let icon: NSImage
    let user: String
    let startTime: UInt64
    let cpu: Double
}

/// Enumerates running applications and (optionally) system processes and
/// computes per-process CPU usage from successive CPU-time samples.
///
/// Efficiency notes:
/// - Static metadata (names, icons, start times) is cached per PID, so a
///   refresh only performs one lightweight `proc_pidinfo` call per process.
/// - Sampling only happens while the dashboard is open; when closed the app
///   performs no polling at all.
final class ProcessSampler {
    private struct SystemMeta {
        let name: String
        let startTime: UInt64
    }

    private struct AppMeta {
        let bundleIdentifier: String?
        let name: String
        let icon: NSImage
        let startTime: UInt64
        let kind: ProcessKind
    }

    private struct CPUSample {
        var cpuTime: UInt64
        var timestamp: UInt64
    }

    private let myPid = getpid()
    private let myUid = getuid()
    private let myBundleIdentifier = Bundle.main.bundleIdentifier
    private let userName = NSUserName()
    private let cores: Int

    private var systemMeta: [pid_t: SystemMeta] = [:]
    private var appMeta: [pid_t: AppMeta] = [:]
    private var samples: [pid_t: CPUSample] = [:]

    private let genericAppIcon: NSImage
    private let genericProcessIcon: NSImage

    init(cores: Int) {
        self.cores = max(cores, 1)
        let workspace = NSWorkspace.shared
        if let icon = Optional(workspace.icon(for: UTType.applicationBundle)) {
            genericAppIcon = icon
        } else {
            genericAppIcon = NSImage(named: NSImage.applicationIconName) ?? NSImage()
        }
        genericProcessIcon = workspace.icon(for: UTType.unixExecutable)
    }

    /// Forget CPU baselines so the next sample starts a fresh measurement.
    /// Cached process metadata is kept.
    func resetBaselines() {
        samples.removeAll(keepingCapacity: true)
    }

    func startTime(for pid: pid_t) -> UInt64 {
        var uid: uid_t = 0
        var start: UInt64 = 0
        if ap_proc_identity(pid, &uid, &start) == 0 {
            return start
        }
        return 0
    }

    /// Enumerate processes and sample CPU usage.
    /// - Parameter includeSystem: Also include background processes owned by the current user.
    func collect(includeSystem: Bool) -> [SampledProcess] {
        let now = DispatchTime.now().uptimeNanoseconds
        var results: [SampledProcess] = []
        results.reserveCapacity(includeSystem ? 320 : 64)

        // ------------------------------------------------------------
        // Applications (via Launch Services / NSWorkspace)
        // ------------------------------------------------------------
        let runningApps = NSWorkspace.shared.runningApplications
        var appPids = Set<pid_t>()
        appPids.reserveCapacity(runningApps.count)

        for app in runningApps {
            let pid = app.processIdentifier
            guard pid > 0, pid != myPid, !appPids.contains(pid) else { continue }
            if let bundleID = app.bundleIdentifier, bundleID == myBundleIdentifier {
                continue
            }

            // Launch Services knows about many background agents as well
            // (WebKit helpers, Dock, menu bar extras, …). Only regular apps
            // belong in the Applications section; the rest are treated as
            // system processes and appear when "Show system processes" is on.
            let kind: ProcessKind = app.activationPolicy == .regular ? .application : .system
            if kind == .system && !includeSystem {
                continue
            }
            appPids.insert(pid)

            let bundleID = app.bundleIdentifier
            let meta: AppMeta
            if let cached = appMeta[pid],
               cached.bundleIdentifier == bundleID,
               cached.kind == kind {
                meta = cached
            } else {
                let name = app.localizedName ?? bundleID ?? "Process \(pid)"
                let icon = app.icon
                    ?? app.executableURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
                    ?? (kind == .application ? genericAppIcon : genericProcessIcon)
                let start = startTime(for: pid)
                meta = AppMeta(
                    bundleIdentifier: bundleID,
                    name: name,
                    icon: icon,
                    startTime: start,
                    kind: kind
                )
                appMeta[pid] = meta
                samples.removeValue(forKey: pid)
            }

            guard let cpuTime = readCPUTime(pid: pid) else {
                samples.removeValue(forKey: pid)
                continue
            }
            let cpu = cpuPercent(pid: pid, cpuTime: cpuTime, now: now)
            results.append(SampledProcess(
                pid: pid,
                name: meta.name,
                kind: meta.kind,
                icon: meta.icon,
                user: userName,
                startTime: meta.startTime,
                cpu: cpu
            ))
        }

        // Drop metadata/samples of applications that are no longer running (or
        // are hidden) so PIDs can be reused cleanly.
        let activeAppPids = Set(results.filter { appMeta[$0.pid] != nil }.map(\.pid))
        if appMeta.count > activeAppPids.count {
            appMeta = appMeta.filter { activeAppPids.contains($0.key) }
        }

        // ------------------------------------------------------------
        // System processes (current user only, not already listed as apps)
        // ------------------------------------------------------------
        if includeSystem {
            let pids = listPids()
            var seenSystemPids = Set<pid_t>()
            seenSystemPids.reserveCapacity(pids.count)

            for pid in pids {
                guard pid > 0, pid != myPid, !appPids.contains(pid) else { continue }

                // Verify ownership and identity on every pass. The process
                // start time detects PID reuse reliably, even if a new
                // process has already accumulated more CPU time than the old.
                var uid: uid_t = 0
                var start: UInt64 = 0
                guard ap_proc_identity(pid, &uid, &start) == 0, uid == myUid else {
                    if systemMeta.removeValue(forKey: pid) != nil {
                        samples.removeValue(forKey: pid)
                    }
                    continue
                }

                var info = systemMeta[pid]
                if info == nil || info!.startTime != start {
                    let name = processName(pid: pid)
                    guard !name.isEmpty else { continue }
                    info = SystemMeta(name: name, startTime: start)
                    systemMeta[pid] = info
                    // A different process now owns this PID: restart sampling.
                    samples.removeValue(forKey: pid)
                }
                guard let cpuTime = readCPUTime(pid: pid) else { continue }
                let meta = info!

                seenSystemPids.insert(pid)
                let cpu = cpuPercent(pid: pid, cpuTime: cpuTime, now: now)
                results.append(SampledProcess(
                    pid: pid,
                    name: meta.name,
                    kind: .system,
                    icon: genericProcessIcon,
                    user: userName,
                    startTime: meta.startTime,
                    cpu: cpu
                ))
            }

            if systemMeta.count > seenSystemPids.count {
                systemMeta = systemMeta.filter { seenSystemPids.contains($0.key) }
            }
            // Remove stale CPU baselines for processes that disappeared.
            let livePids = appPids.union(seenSystemPids)
            if samples.count > livePids.count {
                samples = samples.filter { livePids.contains($0.key) }
            }
        } else if samples.count > appPids.count {
            let livePids = appPids
            samples = samples.filter { livePids.contains($0.key) }
        }

        return results
    }

    // MARK: - Sampling helpers

    private func readCPUTime(pid: pid_t) -> UInt64? {
        var cpuTime: UInt64 = 0
        let err = ap_proc_cputime(pid, &cpuTime)
        return err == 0 ? cpuTime : nil
    }

    private func cpuPercent(pid: pid_t, cpuTime: UInt64, now: UInt64) -> Double {
        defer {
            samples[pid] = CPUSample(cpuTime: cpuTime, timestamp: now)
        }
        guard let previous = samples[pid] else { return 0 }
        let deltaTime = now > previous.timestamp ? now - previous.timestamp : 0
        guard deltaTime > 0, cpuTime >= previous.cpuTime else { return 0 }
        let deltaCPU = cpuTime - previous.cpuTime
        let percent = Double(deltaCPU) / Double(deltaTime) * 100.0
        let maximum = Double(cores) * 100.0
        return min(max(percent, 0), maximum)
    }

    // MARK: - libproc helpers

    private func listPids() -> [pid_t] {
        let required = ap_list_pids(nil, 0)
        guard required > 0 else { return [] }
        let capacity = Int(required) / MemoryLayout<pid_t>.size + 64
        var buffer = [pid_t](repeating: 0, count: capacity)
        let used = buffer.withUnsafeMutableBufferPointer { pointer in
            ap_list_pids(pointer.baseAddress, Int32(pointer.count))
        }
        guard used > 0 else { return [] }
        let count = min(Int(used) / MemoryLayout<pid_t>.size, capacity)
        var result: [pid_t] = []
        result.reserveCapacity(count)
        for index in 0..<count where buffer[index] > 0 {
            result.append(buffer[index])
        }
        return result
    }

    private func processName(pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let length = buffer.withUnsafeMutableBufferPointer { pointer in
            ap_proc_name(pid, pointer.baseAddress, Int32(pointer.count))
        }
        guard length > 0 else { return "" }
        return String(cString: buffer)
    }
}
