import AppKit

enum ProcessKind {
    case application
    case system
}

/// A running application or background process shown in the dashboard.
struct ProcessItem: Identifiable {
    let pid: pid_t
    let name: String
    let kind: ProcessKind
    let icon: NSImage
    let user: String
    let startTime: UInt64
    /// CPU usage in percent of a single core (100% = one fully used core).
    var cpu: Double
    /// CPU limit as a fraction of a single core. 0 means "not limited".
    var limit: Double

    var id: pid_t { pid }
    var isLimited: Bool { limit > 0 }
}

/// A limit currently enforced by the limiter for one process.
struct ActiveLimit {
    let pid: pid_t
    let name: String
    var startTime: UInt64
    var limit: Double
}

enum SortKey: Int, CaseIterable, Identifiable {
    case name = 0
    case pid = 1
    case cpu = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .name: return "Name"
        case .pid: return "PID"
        case .cpu: return "CPU Usage"
        }
    }
}

/// Maps between the slider position and the CPU limit understood by the
/// limiter. The slider has 10 units:
///   - the first half covers 1% … 100% (one core) for fine control,
///   - the second half covers 100% … N×100% (all cores).
enum LimitScale {
    static let sliderMax: Double = 10
    static let minimumLimit: Double = 0.01

    static func limit(fromSlider raw: Double, cores: Int) -> Double {
        let ncpu = max(cores, 1)
        let clamped = min(max(raw, 0), sliderMax)
        let limit: Double
        if ncpu > 2 {
            let half = sliderMax / 2
            if clamped <= half {
                limit = clamped / half
            } else {
                limit = 1 + (clamped - half) / half * Double(ncpu - 1)
            }
        } else {
            limit = clamped / sliderMax * Double(ncpu)
        }
        return max(minimumLimit, limit)
    }

    static func sliderValue(fromLimit limit: Double, cores: Int) -> Double {
        let ncpu = max(cores, 1)
        guard limit > 0 else { return sliderMax }
        if ncpu > 2 {
            let half = sliderMax / 2
            if limit <= 1 {
                return min(max(limit * half, 0), sliderMax)
            }
            return min(max(half + (limit - 1) / Double(ncpu - 1) * half, 0), sliderMax)
        }
        return min(max(limit / Double(ncpu) * sliderMax, 0), sliderMax)
    }

    static func percent(fromLimit limit: Double) -> Int {
        max(1, Int((limit * 100).rounded()))
    }

    static func format(limit: Double) -> String {
        limit <= 0 ? "Not limited" : "\(percent(fromLimit: limit))%"
    }
}
