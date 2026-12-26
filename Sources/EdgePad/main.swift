import AppKit
import CMultitouch
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let engine = PadEngine()
    private lazy var input = Input(engine: engine)
    private lazy var indicator = Indicator(engine: engine)
    private lazy var settingsWindow = SettingsWindow(store: engine.store)
    private lazy var welcomeWindow = WelcomeWindow(engine: engine) { [weak self] in self?.settingsWindow.show() }
    private var accessibilityReady = false
    private var statusItem: NSStatusItem!
    private var permissionTimer: Timer?
    private var trackpadCount = 0

    private func reconnectTrackpads() {
        trackpadCount = Int(input.startTrackpad())
        NSLog("Glyde: now \(trackpadCount) trackpad(s)")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setUpMenu()
        Updater.shared.start()
        if CommandLine.arguments.contains("--check-updates") { Updater.shared.checkNow() }   // for testing

        engine.onActiveChanged = { [weak self] on in
            on ? self?.indicator.show() : self?.indicator.hide()
        }

        trackpadCount = Int(input.startTrackpad())
        NSLog("Glyde: found \(trackpadCount) trackpad(s)")

        // Trackpads stop reporting after sleep; reconnect on wake.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.reconnectTrackpads() }
        }
        // A Magic Trackpad can connect (or disconnect) any time, e.g. after login: look every few seconds.
        Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            guard let self, !self.engine.state.active else { return }
            let now = Int(ep_multitouch_device_count())
            if now >= 0, now != self.trackpadCount { self.reconnectTrackpads() }
        }

        if CommandLine.arguments.contains("--settings") { settingsWindow.show() }

        // Developer preview: `EdgePad --preview` keeps the indicator on screen.
        if CommandLine.arguments.contains("--preview") {
            engine.state.leftValue = SystemControls.volume() ?? 0.4
            engine.state.rightValue = SystemControls.brightness() ?? 0.6
            engine.state.zone = .left
            if CommandLine.arguments.contains("--preview-draw") {
                // A half-drawn circle in the middle.
                engine.state.zone = .middle
                engine.state.stroke = (0...26).map { i in
                    let a = CGFloat.pi / 2 + CGFloat(i) / 32 * 2 * .pi
                    return CGPoint(x: 0.5 + 0.16 * cos(a), y: 0.38 + 0.24 * sin(a))
                }
            }
            indicator.show()
            return
        }

        // The first time, the welcome window explains the permission before macOS asks for it.
        let firstRun = !WelcomeWindow.isDone || CommandLine.arguments.contains("--welcome")
        if firstRun { welcomeWindow.show() }

        if !startTapIfAllowed(prompt: !firstRun) {
            // Keep checking until the person grants Accessibility.
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                if self?.startTapIfAllowed(prompt: false) == true { timer.invalidate() }
            }
        }
    }

    private func startTapIfAllowed(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options), input.startEventTap() else {
            updateMenu(ready: false)
            return false
        }
        updateMenu(ready: true)
        return true
    }

    // MARK: Menu bar

    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    private func setUpMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = MenuBarIcon.make()

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(statusLine)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        if Updater.shared.isAvailable {
            let update = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
            update.target = self
            menu.addItem(update)
        }
        let welcome = NSMenuItem(title: "Welcome Guide…", action: #selector(openWelcome), keyEquivalent: "")
        welcome.target = self
        menu.addItem(welcome)
        let privacy = NSMenuItem(title: "Open Accessibility Settings…", action: #selector(openAccessibility), keyEquivalent: "")
        privacy.target = self
        menu.addItem(privacy)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit \(Brand.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private func updateMenu(ready: Bool) {
        accessibilityReady = ready
        statusLine.title = ready ? "Hold \(engine.store.general.holdKey.shortTitle) to use the pad"
                                 : "Needs Accessibility permission"
    }

    // The hold key can change in Settings, so refresh the first line each time the menu opens.
    func menuWillOpen(_ menu: NSMenu) {
        updateMenu(ready: accessibilityReady)
    }

    @objc private func openWelcome() {
        welcomeWindow.show()
    }

    @objc private func checkForUpdates() {
        Updater.shared.checkNow()
    }

    @objc private func openSettings() {
        settingsWindow.show()
    }

    func applicationWillTerminate(_ notification: Notification) {
        SystemControls.pauseSystemShortcuts(false)
        engine.store.save()   // changes made in the last moment before quitting
    }

    // Double-clicking a .glyde (or older .edgepad) file adds its layouts.
    func application(_ application: NSApplication, open urls: [URL]) {
        settingsWindow.show()
        LayoutTransfer.importFiles(urls, into: engine.store)
    }

    // Opening EdgePad again (e.g. from Finder or Spotlight) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return true
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
