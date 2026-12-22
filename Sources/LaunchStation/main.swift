import AppKit
import LaunchStationCore
import SwiftUI

/// Connects the parts: menu bar item, shortcut, gesture, launcher and Settings.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = Store()
    private lazy var launcher = LauncherController(store: store)
    private let hotkeys = HotkeyCenter()
    private var gestures: GestureCenter?
    private let switches = GestureSwitches()
    private var quitSignal: DispatchSourceSignal?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var appearanceObserver: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A test window should be easy to find in the Dock; the real launcher stays out of it.
        NSApp.setActivationPolicy(Options.current.windowed ? .regular : .accessory)
        NSApp.mainMenu = makeMenu()

        appearanceObserver = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { [store] app, _ in
            MainActor.assumeIsolated {
                store.systemDark = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            }
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "LaunchStation")
        let menu = NSMenu()
        menu.addItem(withTitle: "Open LaunchStation", action: #selector(openLauncher), keyEquivalent: "")
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit LaunchStation", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        store.onShowSettings = { [weak self] in self?.showSettings() }
        store.onPreferencesChanged = { [weak self] in self?.apply($0) }
        hotkeys.action = { [weak self] in self?.launcher.toggle() }
        gestures = GestureCenter { [weak self] in self?.recognized($0) }
        gestures?.onHand = { [store] in store.clicks.hand(isDown: $0, at: store.now) }
        launcher.onFullScreen = { [switches] in switches.isLauncherOpen = $0 }
        // So macOS's gestures come back even when something else ends the app.
        signal(SIGTERM, SIG_IGN)
        let quit = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        quit.setEventHandler { NSApp.terminate(nil) }
        quit.resume()
        quitSignal = quit
        lastHotkey = store.preferences.hotkey
        hotkeys.register(lastHotkey)
        apply(store.preferences)
        missionControl.start()
        store.start()

        // Opened at login, it waits quietly. Opened by hand, it shows itself.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin, !openedFiles { launcher.show() }
    }

    private var lastHotkey: Hotkey?
    /// Opened with an icon pack, so the launcher shouldn't cover the question about it.
    private var openedFiles = false

    /// Double-clicking an icon pack in Finder.
    func application(_ application: NSApplication, open urls: [URL]) {
        openedFiles = true
        // Later, because macOS can call this before the app has finished launching.
        DispatchQueue.main.async { [store] in for url in urls where url.isFileURL { store.installPack(url, asking: true) } }
    }

    private let missionControl = MissionControlWatcher()

    /// Puts changed settings into effect.
    private func apply(_ preferences: Preferences) {
        gestures?.isEnabled = preferences.gestureEnabled
        // A test copy leaves macOS's settings alone.
        if !Options.current.windowed { switches.use(preferences.gestureEnabled ? preferences.gesture : nil) }
        if preferences.hotkey != lastHotkey {
            lastHotkey = preferences.hotkey
            hotkeys.register(preferences.hotkey)
        }
        launcher.modeChanged()
    }

    /// The chosen gesture opens the launcher and its opposite closes it.
    private func recognized(_ gesture: TrackpadGesture) {
        if gesture == store.preferences.gesture {
            // That swipe is meant for Mission Control, which closes with it.
            if !missionControl.isOpen { launcher.show() }
        }
        else if gesture == store.preferences.gesture.opposite { launcher.hide() }
    }

    /// Clicking the Dock icon, or opening the app again.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        launcher.toggle()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.saveNow()
        if !Options.current.windowed { switches.restore() }
    }

    @objc private func openLauncher() { launcher.show() }

    /// Opens Settings, closing a full-screen launcher that would cover it.
    @objc private func showSettings() {
        store.onDismiss()
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(store: store, hotkeys: hotkeys)))
            window.title = "LaunchStation Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.setContentSize(CGSize(width: 580, height: 480))
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Without a main menu, ⌘C, ⌘V and ⌘A do nothing in text fields.
    private func makeMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title), holder = NSMenuItem()
            items.forEach(menu.addItem)
            holder.submenu = menu
            main.addItem(holder)
        }
        add("LaunchStation", [
            NSMenuItem(title: "About LaunchStation", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""),
            NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ","),
            .separator(),
            NSMenuItem(title: "Quit LaunchStation", action: #selector(NSApplication.terminate), keyEquivalent: "q"),
        ])
        add("Edit", [
            NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"),
            .separator(),
            NSMenuItem(title: "Cut", action: #selector(NSText.cut), keyEquivalent: "x"),
            NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: "Paste", action: #selector(NSText.paste), keyEquivalent: "v"),
            NSMenuItem(title: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a"),
        ])
        add("Window", [NSMenuItem(title: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")])
        return main
    }
}

if let preview = Options.current.previewPack {
    exit(MainActor.assumeIsolated { PackPreview.run(pack: preview.pack, to: preview.output, style: Options.current.previewStyle) })
}

let delegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
