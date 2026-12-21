import AppKit
import DockMateCore

final class DisplayController {
    private let hardware = DisplayHardware()
    private let defaults = UserDefaults.standard
    private var filter = DockFilter()
    private var watchdog: Timer?
    private var preview: Timer?
    private var observers: [NSObjectProtocol] = []
    private var sleeping = false
    private var login = LoginGuard()
    private var lockObservers: [NSObjectProtocol] = []

    private var sessionReady: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["kCGSSessionOnConsoleKey"] as? Bool == true
            && session["kCGSessionLoginDoneKey"] as? Bool == true
            && session["CGSSessionScreenIsLocked"] as? Bool != true
    }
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

    func start() {
        guard !running else { return }
        running = true
        restoring = disabledByApp && !automatic
        CGDisplayRegisterReconfigurationCallback(displayChanged, Unmanaged.passUnretained(self).toOpaque())
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                self.login.pause(at: self.now)
                self.filter = DockFilter()
                if note.name == NSWorkspace.willSleepNotification {
                    self.sleeping = true
                    self.prepareForLogin()
                    return
                }
                if note.name == NSWorkspace.didWakeNotification { self.sleeping = false }
                self.refresh()
            })
        }
        let distributed = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            lockObservers.append(distributed.addObserver(forName: Notification.Name(name),
                object: nil, queue: .main) { [weak self] _ in
                    guard let self else { return }
                    self.login.setLocked(locked, at: self.now)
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
        guard !sleeping, login.allowsOff(sessionReady: sessionReady, at: now),
              let current = hardware.snapshot(), current.canDisable,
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

    // Keep the recovery marker during login so a confirmed manual choice survives wake.
    private func prepareForLogin() {
        guard disabledByApp, hardware.snapshot()?.panelOn == false else { return }
        do { try enablePanel() }
        catch { lastError = error.localizedDescription }
    }

    private func enablePanel() throws {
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
        lastError = nil
    }

    func restore() throws {
        try enablePanel()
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
            if stable { onDock?(sample.connected > 0) }
        }
        let allowed = login.allowsOff(sessionReady: sessionReady, at: now)
        if !allowed && sample.connected > 0 && !restoring {
            if disabledByApp && !sample.panelOn && now >= nextAttempt {
                nextAttempt = now + 1
                prepareForLogin()
            }
            return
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
        CGDisplayRemoveReconfigurationCallback(displayChanged, Unmanaged.passUnretained(self).toOpaque())
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers.removeAll()
        for observer in lockObservers { DistributedNotificationCenter.default().removeObserver(observer) }
        lockObservers.removeAll()
    }
}

private let displayChanged: CGDisplayReconfigurationCallBack = { _, flags, context in
    guard !flags.contains(.beginConfigurationFlag), let context else { return }
    let controller = Unmanaged<DisplayController>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async { controller.refresh() }
}
