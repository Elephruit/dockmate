import AppKit
import CoreGraphics
import DockMateCore
import Darwin

final class DisplayHardware {
    private typealias Configure = @convention(c) (CGDisplayConfigRef, UInt32, Bool) -> Int32
    private typealias List = @convention(c) (UInt32, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?) -> Int32
    private let library: UnsafeMutableRawPointer?
    private let configure: Configure?
    private let list: List?
    init() {
        let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        library = handle
        configure = handle.flatMap { dlsym($0, "SLSConfigureDisplayEnabled") }
            .map { unsafeBitCast($0, to: Configure.self) }
        list = handle.flatMap { dlsym($0, "SLSGetDisplayList") }
            .map { unsafeBitCast($0, to: List.self) }
    }

    var isSupported: Bool { configure != nil && list != nil }
    func snapshot() -> DockState? {
        var ids = [UInt32](repeating: 0, count: 64)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(64, &ids, &count) == .success else { return nil }
        var connected = 0
        var usable = 0
        var panelOn = false
        for id in ids.prefix(Int(count)) {
            switch CGDisplayIsBuiltin(id) {
            case 1:
                panelOn = true
            case 0:
                if DockState.isPlaceholder(vendor: CGDisplayVendorNumber(id),
                                           model: CGDisplayModelNumber(id)) { continue }
                connected += 1
                if CGDisplayIsActive(id) == 1 && CGDisplayIsAsleep(id) == 0 { usable += 1 }
            default: return nil
            }
        }
        return DockState(connected: connected, usable: usable, panelOn: panelOn)
    }

    var builtInID: CGDirectDisplayID? {
        var ids = [UInt32](repeating: 0, count: 64)
        var count: UInt32 = 0
        if let list, list(64, &ids, &count) == 0,
           let id = ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) == 1 }) {
            return id
        }
        return nil
    }

    func setEnabled(_ enabled: Bool, id: UInt32) throws {
        guard let configure else {
            throw Failure("Built-in display control is unavailable on this Mac or macOS version.")
        }
        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else { throw Failure("Cannot begin display configuration (\(begin.rawValue)).") }
        let result = configure(config, id, enabled)
        guard result == 0 else {
            CGCancelDisplayConfiguration(config)
            throw Failure("macOS rejected the display change (\(result)).")
        }
        // Session-only: do not write a permanent system display configuration.
        let commit = CGCompleteDisplayConfiguration(config, .forSession)
        guard commit == .success else { throw Failure("Cannot apply display configuration (\(commit.rawValue)).") }
    }
}

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
