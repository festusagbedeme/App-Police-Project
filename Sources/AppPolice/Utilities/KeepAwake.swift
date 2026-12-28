import Foundation
import IOKit.pwr_mgt

/// Keep Awake modes, modelled on the free Keep Awake feature of Mac 4
/// Breakfast:
///  - Screen keeps the display and the Mac awake (audio/video, reading, demos).
///  - Mac keeps the Mac awake while the display may sleep (downloads, backups).
/// Lid-closed operation is intentionally not included, as it needs a root helper.
enum KeepAwakeMode: String, CaseIterable, Identifiable {
    case off
    case screen
    case mac

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .screen: return "Screen"
        case .mac: return "Mac"
        }
    }

    /// Short one-line summary used in banners and menus.
    var bannerSummary: String {
        switch self {
        case .off: return "Off"
        case .screen: return "Screen stays on"
        case .mac: return "Mac stays awake · display may sleep"
        }
    }

    /// Longer explanation shown in Settings.
    var explanation: String {
        switch self {
        case .off:
            return "Keep Awake is off. Your Mac follows its normal Energy Saver sleep settings."
        case .screen:
            return "Screen keeps the display and the Mac awake — useful for reading, presentations or watching a long-running task."
        case .mac:
            return "Mac keeps the Mac awake while the display can sleep on its own schedule — downloads and backups keep running."
        }
    }
}

/// Thin wrapper around a single IOKit power assertion, so the assertion is
/// always released exactly when the mode changes or the app quits.
final class KeepAwakeController {
    private var assertionID: IOPMAssertionID = 0
    private(set) var activeMode: KeepAwakeMode = .off

    @discardableResult
    func start(mode: KeepAwakeMode) -> Bool {
        guard mode != .off else {
            stop()
            return true
        }
        if activeMode == mode, assertionID != 0 { return true }
        stop()

        let type: CFString
        let name: CFString
        switch mode {
        case .screen:
            type = kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
            name = "Keep display awake (AppPolice)" as CFString
        case .mac:
            type = kIOPMAssertionTypePreventUserIdleSystemSleep as CFString
            name = "Keep Mac awake, display may sleep (AppPolice)" as CFString
        case .off:
            return true
        }

        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            type,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            name,
            &id
        )
        guard result == kIOReturnSuccess else {
            assertionID = 0
            activeMode = .off
            return false
        }
        assertionID = id
        activeMode = mode
        return true
    }

    func stop() {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        activeMode = .off
    }

    deinit {
        stop()
    }
}
