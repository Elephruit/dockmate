import XCTest
@testable import DockMateCore

final class PolicyTests: XCTestCase {
    func testLoginStaysVisibleThroughWakeAndLateLockNotification() {
        var login = LoginGuard()
        login.pause(at: 10)
        XCTAssertFalse(login.allowsOff(sessionReady: true, at: 11))
        login.setLocked(true, at: 12)
        XCTAssertFalse(login.allowsOff(sessionReady: true, at: 80))
        login.setLocked(false, at: 81)
        XCTAssertFalse(login.allowsOff(sessionReady: true, at: 82))
        XCTAssertFalse(login.allowsOff(sessionReady: false, at: 86))
        XCTAssertFalse(login.allowsOff(sessionReady: true, at: 87))
        XCTAssertTrue(login.allowsOff(sessionReady: true, at: 92))
    }

    func testWakeAndPartialDisconnectRequireDrawableMonitor() {
        for owned in [true, false] {
            for count in [1, 2] {
                let ready = DockState(connected: count, usable: 1, panelOn: true)
                XCTAssertEqual(ready.action(owned: owned, automatic: !owned, restoring: false), .disable)
                let waking = DockState(connected: count, usable: 0, panelOn: true)
                XCTAssertEqual(waking.action(owned: owned, automatic: true, restoring: false), .wait)
                XCTAssertEqual(ready.action(owned: false, automatic: false, restoring: false), .wait)
            }
        }
    }

    func testLastUnplugAndManualRecoveryTakePriorityOverAutomaticOff() {
        XCTAssertTrue(DockState.isPlaceholder(vendor: 0x756e6b6e, model: 0x76697274))
        XCTAssertFalse(DockState.isPlaceholder(vendor: 1552, model: 1))
        for count in [0, 1] {
            for active in [false, true] {
                let state = DockState(connected: count, usable: count, panelOn: active)
                XCTAssertEqual(state.action(owned: true, automatic: true, restoring: count > 0),
                               active ? .clearRecovery : .restore)
            }
        }
    }

    func testFlappingWakeAndUnknownReadRestartSettlingButUnplugIsImmediate() {
        var filter = DockFilter()
        let ready = DockState(connected: 1, usable: 1, panelOn: true)
        XCTAssertFalse(filter.accept(ready, at: 0))
        XCTAssertFalse(filter.accept(nil, at: 0.5))
        XCTAssertFalse(filter.accept(ready, at: 0.8))
        XCTAssertTrue(filter.accept(ready, at: 1.5))
        XCTAssertTrue(filter.accept(DockState(connected: 0, usable: 0, panelOn: false), at: 1.51))
    }

    func testBothDirectionsSurviveRepeatedEventsAndRelaunch() throws {
        for baseline in [true, false] {
            var current = baseline
            var saved: Bool?
            var writes = 0
            func launch() -> ScrollPolicy {
                ScrollPolicy(original: saved, read: { current }, write: {
                    XCTAssertEqual(saved, baseline)
                    current = $0
                    writes += 1
                }, save: { saved = $0 })
            }
            let first = launch()
            try first.update(docked: true)
            try first.update(docked: true)
            let second = launch()
            try second.update(docked: true)
            XCTAssertEqual(current, !baseline)
            try second.update(docked: false)
            XCTAssertNil(saved)
            XCTAssertEqual(current, baseline)
            XCTAssertEqual(writes, 2)
        }
    }

    func testRejectedWritesRetainBaselineForRecovery() throws {
        var current = true
        var saved: Bool?
        var blocked = true
        let policy = ScrollPolicy(original: nil, read: { current }, write: {
            if !blocked { current = $0 }
        }, save: { saved = $0 })
        XCTAssertThrowsError(try policy.update(docked: true))
        blocked = false
        try policy.update(docked: true)
        blocked = true
        XCTAssertThrowsError(try policy.update(docked: false))
        XCTAssertEqual(saved, true)
        blocked = false
        try policy.update(docked: false)
        XCTAssertTrue(current)
        XCTAssertNil(saved)
    }
}
