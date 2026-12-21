import AppKit
import DockMateCore

final class DisplayController {
    private let hardware = DisplayHardware()
    private let defaults = UserDefaults.standard
    private let power = DockPower()
    private var filter = DockFilter()
    private var watchdog: Timer?
    private var preview: Timer?
    private var observers: [NSObjectProtocol] = []
    private var sleeping = false
    private var restoring = false
    private var nextAttempt: TimeInterval = 0
    private var offAttempts = 0
    private var running = false
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private(set) var state: DockState?
    private(set) var lastError: String?
    var onChange: (() -> Void)?
    var onDock: ((Bool) -> Void)?
    var isSupported: Bool { hardware.isSupported }
    var awaitingConfirmation: Bool { preview != nil }
    var disabledByApp: Bool { defaults.bool(forKey: "displayRestorePending") }
    var automatic: Bool { defaults.bool(forKey: "autoOffWhenDocked") }
    var powerError: String? { power.errorMessage }

    func start() {
        guard !running else { return }
        running = true
        restoring = disabledByApp && !automatic
        CGDisplayRegisterReconfigurationCallback(displayChanged, Unmanaged.passUnretained(self).toOpaque())
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                self.sleeping = note.name == NSWorkspace.willSleepNotification
                self.filter = DockFilter()
                self.refresh()
            })
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        watchdog = timer
        RunLoop.main.add(timer, forMode: .common)
        refresh()
    }

    func setAutomatic(_ enabled: Bool) {
        defaults.set(enabled, forKey: "autoOffWhenDocked")
        if enabled { keepOff() }
        else if disabledByApp {
            requestRestore()
            return
        }
        refresh()
    }

    func turnOff(manual: Bool = true) throws {
        guard let current = hardware.snapshot(), current.canDisable,
              let id = hardware.builtInID else {
            throw Failure("Wait for an active external monitor before turning off the built-in display.")
        }
        defaults.set(id, forKey: "builtInRecoveryID")
        defaults.set(true, forKey: "displayRestorePending")
        guard defaults.synchronize() else { throw Failure("Could not save display recovery settings.") }
        offAttempts += 1
        nextAttempt = now + 2
        do { try hardware.setEnabled(false, id: id) }
        catch {
            stopDisabling(error.localizedDescription)
            throw error
        }
        lastError = nil
        if manual {
            let timer = Timer(timeInterval: 15, repeats: false) { [weak self] _ in self?.requestRestore() }
            preview = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        refresh()
    }

    private func stopDisabling(_ reason: String) {
        defaults.set(false, forKey: "autoOffWhenDocked")
        requestRestore()
        lastError = reason
    }

    func keepOff() {
        preview?.invalidate()
        preview = nil
        onChange?()
    }

    func requestRestore() {
        restoring = true
        nextAttempt = 0
        keepOff()
        refresh()
    }

    private func finishRestore() {
        restoring = false
        offAttempts = 0
        nextAttempt = 0
        defaults.removeObject(forKey: "displayRestorePending")
        defaults.removeObject(forKey: "builtInRecoveryID")
        lastError = nil
        keepOff()
    }

    func restore() throws {
        if hardware.snapshot()?.panelOn != true {
            let saved = defaults.object(forKey: "builtInRecoveryID") as? NSNumber
            guard let id = hardware.builtInID ?? saved?.uint32Value else {
                throw Failure("Waiting for macOS to detect the built-in display.")
            }
            do { try hardware.setEnabled(true, id: id) }
            catch { if hardware.snapshot()?.panelOn != true { throw error } }
            guard hardware.snapshot()?.panelOn == true else {
                throw Failure("Waiting for the built-in display to return.")
            }
        }
        finishRestore()
    }

    func refresh() {
        guard running, !sleeping else { return }
        let sample = hardware.snapshot()
        let changed = state != sample
        state = sample
        defer { if changed || lastError != nil { onChange?() } }
        let stable = filter.accept(sample, at: now)
        guard let sample else { return }
        if !sample.panelOn { offAttempts = 0 }

        // A settings write must never delay the first unplug recovery attempt.
        defer {
            if stable {
                power.update(docked: sample.connected > 0)
                onDock?(sample.connected > 0)
            }
        }
        let action = sample.action(owned: disabledByApp, automatic: automatic && isSupported,
                                   restoring: restoring)
        switch action {
        case .restore:
            if !restoring { nextAttempt = 0 }
            restoring = true
            guard now >= nextAttempt else { return }
            nextAttempt = now + 1
            do { try restore() } catch {
                lastError = error.localizedDescription
                if sample.connected == 0 && hardware.builtInID == nil {
                    power.update(docked: false)
                    power.recoverPanel()
                }
            }
        case .clearRecovery: finishRestore()
        case .disable:
            guard stable, now >= nextAttempt else { return }
            guard offAttempts < 2 else {
                stopDisabling("macOS kept the built-in display on. Automatic shutoff paused.")
                return
            }
            do { try turnOff(manual: false) } catch { lastError = error.localizedDescription }
        case .wait: break
        }
    }

    func stop() throws {
        if disabledByApp || restoring {
            restoring = true
            try restore()
        }
        running = false
        watchdog?.invalidate()
        power.update(docked: false)
        CGDisplayRemoveReconfigurationCallback(displayChanged, Unmanaged.passUnretained(self).toOpaque())
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers.removeAll()
    }
}

private let displayChanged: CGDisplayReconfigurationCallBack = { _, flags, context in
    guard !flags.contains(.beginConfigurationFlag), let context else { return }
    let controller = Unmanaged<DisplayController>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async { controller.refresh() }
}
