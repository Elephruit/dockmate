import Foundation
import IOKit.pwr_mgt

final class DockPower {
    private var assertions: [String: IOPMAssertionID] = [:]
    private var lastRecovery = Date.distantPast
    private(set) var errorMessage: String?

    func update(docked: Bool) {
        errorMessage = nil
        guard docked else {
            for id in assertions.values { IOPMAssertionRelease(id) }
            assertions.removeAll()
            return
        }
        for type in [kIOPMAssertionTypePreventUserIdleSystemSleep,
                     kIOPMAssertionTypePreventUserIdleDisplaySleep] where assertions[type] == nil {
            var id: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "DockMate: external monitors connected" as CFString, &id)
            if result == kIOReturnSuccess { assertions[type] = id }
            else { errorMessage = "Could not prevent idle sleep." }
        }
    }

    private var lidOpen: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        let state = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString,
                                                    kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (state as? Bool) == false
    }

    // Only after direct recovery failed and macOS lost the built-in display slot.
    func recoverPanel() {
        guard lidOpen, Date().timeIntervalSince(lastRecovery) > 30 else { return }
        lastRecovery = Date()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        do { try process.run() } catch { errorMessage = error.localizedDescription; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard self?.lidOpen == true else { return }
            var id: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("DockMate: restore screen" as CFString, kIOPMUserActiveLocal, &id)
        }
    }
}
