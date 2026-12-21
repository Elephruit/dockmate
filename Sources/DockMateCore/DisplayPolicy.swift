import Foundation
/// One coherent observation drives the display, scrolling and power decisions.
public struct DockState: Equatable {
    public let connected: Int
    public let usable: Int
    public let panelOn: Bool

    public init(connected: Int, usable: Int, panelOn: Bool) {
        self.connected = connected
        self.usable = usable
        self.panelOn = panelOn
    }

    public static func isPlaceholder(vendor: UInt32, model: UInt32) -> Bool {
        // WindowServer can create an active "unkn"/"virt" screen when headless.
        vendor == 0x756e6b6e && model == 0x76697274
    }

    public var canDisable: Bool { panelOn && connected > 0 && usable > 0 }

    public enum Action { case restore, disable, clearRecovery, wait }

    public func action(owned: Bool, automatic: Bool, restoring: Bool) -> Action {
        if restoring || (owned && connected == 0) {
            return panelOn ? .clearRecovery : .restore
        }
        if canDisable && (automatic || owned) { return .disable }
        return .wait
    }
}

/// Accept unplug immediately. Require a stable configuration before disabling a panel.
public struct DockFilter {
    private var candidate: DockState?
    private var since: TimeInterval = 0
    public init() {}
    public mutating func accept(_ state: DockState?, at now: TimeInterval) -> Bool {
        if state != candidate {
            candidate = state
            since = now
        }
        guard let state else { return false }
        return state.connected == 0 || now - since >= 0.6
    }
}
