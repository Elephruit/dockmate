import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let scroll = ScrollController()
    private let displays = DisplayController()
    private var docked: Bool?
    private let panel = DockPanel()
    private let popover = NSPopover()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png")
            .flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(systemSymbolName: "display", accessibilityDescription: "DockMate")
        image?.size = NSSize(width: 20, height: 20)
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "DockMate — mouse & monitors"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        popover.behavior = .transient
        popover.contentViewController = panel
        panel.onScroll = { [weak self] in self?.toggleScroll() }
        panel.onDisplay = { [weak self] in self?.toggleDisplay() }
        panel.onKeepOff = { [weak self] in self?.keepDisplayOff() }
        panel.onAutomatic = { [weak self] in self?.toggleAutomatic() }
        panel.onRecovery = { [weak self] in self?.recoveryError() }
        panel.onLogin = { [weak self] in self?.toggleLogin() }
        panel.onLoginSettings = { [weak self] in self?.loginSettings() }
        panel.onAbout = { [weak self] in self?.about() }
        panel.onQuit = { [weak self] in self?.quit() }
        displays.onChange = { [weak self] in self?.refreshPanel() }
        displays.onDock = { [weak self] docked in
            guard let self else { return }
            guard self.scroll.available else { return }
            let previous = self.scroll.errorMessage
            if self.docked != docked || previous != nil || self.scroll.reversed != (docked && self.scroll.enabled) {
                self.docked = docked
                self.scroll.update(docked: docked)
                self.refreshPanel()
            }
        }
        displays.start()
        refreshPanel()
    }

    @objc private func togglePanel() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }

        refreshPanel()
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func refreshPanel() {
        let state = displays.state
        panel.update(PanelState(
            externalCount: state?.connected ?? 0,
            reverseMouse: scroll.enabled,
            scrollRunning: scroll.reversed,
            automatic: displays.automatic,
            scrollAvailable: scroll.available,
            builtInOn: state?.panelOn ?? true,
            displayAvailable: displays.isSupported,
            canChangeDisplay: displays.isSupported && (displays.disabledByApp || state?.canDisable == true || state?.panelOn == false),
            confirmingDisplay: displays.awaitingConfirmation,
            recoveryError: displays.lastError ?? scroll.errorMessage,
            launchAtLogin: SMAppService.mainApp.status == .enabled,
            loginNeedsApproval: SMAppService.mainApp.status == .requiresApproval
        ))
        popover.contentSize = panel.preferredContentSize
        statusItem.button?.toolTip = displays.lastError ?? scroll.errorMessage ?? "DockMate — mouse & monitors"
    }

    @objc private func toggleScroll() {
        scroll.enabled.toggle()
        scroll.update(docked: docked ?? false)
        refreshPanel()
    }

    private func toggleAutomatic() {
        displays.setAutomatic(!displays.automatic)
        refreshPanel()
    }

    @objc private func toggleDisplay() {
        do {
            if displays.disabledByApp || displays.state?.panelOn == false {
                displays.setAutomatic(false)
                if !displays.disabledByApp && displays.state?.panelOn == false { displays.requestRestore() }
            }
            else { try displays.turnOff() }
        } catch { alert("Display change failed", error.localizedDescription) }
        refreshPanel()
    }

    @objc private func keepDisplayOff() { displays.keepOff() }
    @objc private func recoveryError() {
        alert("DockMate needs attention", displays.lastError ?? scroll.errorMessage ?? "Try turning the built-in display on again.")
    }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { alert("Could not update Launch at Login", error.localizedDescription) }
        refreshPanel()
    }
    @objc private func loginSettings() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func about() {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "Development"
        let build = info["CFBundleVersion"] as? String ?? "local"
        let copyright = info["NSHumanReadableCopyright"] as? String ?? ""
        alert("DockMate", """
        Version \(version) (\(build))
        \(copyright)

        Reverse when docked changes scrolling for both mouse and trackpad. Auto-off switches off the built-in display. Both restore on unplug or quit.
        """)
    }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        do { try displays.stop() } catch {
            alert("Restore the built-in display before quitting", error.localizedDescription)
            return .terminateCancel
        }
        scroll.update(docked: false)
        if let error = scroll.errorMessage {
            alert("Could not restore scrolling", error)
            displays.start()
            return .terminateCancel
        }
        return .terminateNow
    }
    private func alert(_ title: String, _ message: String) {
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

if let index = CommandLine.arguments.firstIndex(of: "--preview-panel") {
    guard CommandLine.arguments.count > index + 1 else {
        fputs("Usage: DockMate --preview-panel <output-directory>\n", stderr)
        exit(1)
    }
    do { try renderPanelPreviews(to: URL(fileURLWithPath: CommandLine.arguments[index + 1])) }
    catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
} else if CommandLine.arguments.contains("--restore-display") {
    do {
        let displays = DisplayController()
        if displays.automatic { displays.setAutomatic(false) }
        try displays.restore()
        print("Built-in display enabled.")
    } catch {
        fputs("\(error.localizedDescription)\n", stderr)
        exit(1)
    }
} else if CommandLine.arguments.contains("--diagnose") {
    let hardware = DisplayHardware()
    print("Display control available:", hardware.isSupported)
    if let state = hardware.snapshot() {
        print("Built-in display online:", state.panelOn)
        print("External monitors connected:", state.connected, "ready:", state.usable)
    } else { print("Display state unavailable") }
    print("Scroll control available:", ScrollController().available)
    print("Automatic shutoff:", DisplayController().automatic)
    print("Display recovery pending:", DisplayController().disabledByApp)
    print("Natural scrolling:", UserDefaults.standard.bool(forKey: "com.apple.swipescrolldirection"))
} else if CommandLine.arguments.contains(where: { ["--login-status", "--enable-login", "--disable-login"].contains($0) }) {
    let service = SMAppService.mainApp
    do {
        if CommandLine.arguments.contains("--enable-login"), service.status != .enabled { try service.register() }
        if CommandLine.arguments.contains("--disable-login"), service.status != .notRegistered { try service.unregister() }
        switch service.status {
        case .enabled: print("Launch at login enabled")
        case .requiresApproval: print("Approval needed in Login Items")
        case .notFound: print("Login item not found")
        default: print("Launch at login disabled")
        }
        print(Bundle.main.bundlePath)
    } catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
} else {
    // One menu item and one display owner, even if launched twice.
    let identifier = Bundle.main.bundleIdentifier ?? "local.elephruit.DockMate"
    if NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
        exit(0)
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
