import AppKit
import LaunchStationCore
import SwiftUI

/// A borderless panel that takes the keyboard.
private final class LauncherPanel: NSPanel {
    // Borderless windows refuse keyboard focus by default, and search needs it.
    override var canBecomeKey: Bool { true }

    /// A panel closes itself on Escape. Step back instead, so Escape clears a search before closing.
    var onCancel: () -> Void = {}
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

/// Owns the launcher's window: a full-screen panel, or an ordinary window for testing.
@MainActor final class LauncherController: NSObject, NSWindowDelegate {
    private let store: Store
    private var window: NSWindow?
    private var windowIsFullScreen = false
    private var monitor: Any?
    private var lastWheelTurn = Date.distantPast
    private var swiping = false
    private let gestureBlocker = SystemGestureBlocker()
    /// Called as the full-screen launcher opens and closes.
    var onFullScreen: (Bool) -> Void = { _ in }
    private weak var blur: NSView?

    init(store: Store) {
        self.store = store
        super.init()
        store.onDismiss = { [weak self] in self?.dismiss() }
        store.backgroundClicked = { [weak self] in self?.dismiss() }
        store.onAppsChanged = { [weak self] in self?.prewarm() }
    }

    private var prewarming: Task<Void, Never>?

    /// Gets icons ready while the full-screen launcher is out of sight.
    private func prewarm() {
        guard !isWindowed, !store.isShown, let screen = NSScreen.main else { return }
        prewarming?.cancel()
        prewarming = Task {
            await store.prewarmIcons(for: screen.frame.size, scale: screen.backingScaleFactor)
            guard !Task.isCancelled, !store.isShown, !isWindowed else { return }
            // Building the window is the slowest part of opening, so it's done before anyone is waiting.
            if window == nil { makeWindow() }
            window?.setFrame(screen.frame, display: false)
            window?.contentView?.layoutSubtreeIfNeeded()
        }
    }

    /// `--windowed` always wins, so a test run can't cover the screen.
    var isWindowed: Bool { Options.current.windowed || store.preferences.windowed }

    /// Opens the launcher, or closes it if it is open.
    func toggle() { store.isShown ? hide() : show() }

    /// Opens the launcher on the screen with the pointer. Does nothing but come forward if it is open.
    func show() {
        guard !store.isShown else { window?.makeKeyAndOrderFront(nil); return }
        if window == nil || windowIsFullScreen == isWindowed { makeWindow() }
        guard let window else { return }
        store.willShow()
        if windowIsFullScreen {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let screen { window.setFrame(screen.frame, display: true) }
            // The desktop starts out sharp and blurs while the icons zoom in.
            window.alphaValue = 1
            blur?.alphaValue = 0
            window.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { $0.duration = 0.45; blur?.animator().alphaValue = 1 }
            gestureBlocker.isBlocking = true
            onFullScreen(true)
        } else {
            window.makeKeyAndOrderFront(nil)
        }
        store.isShown = true
        installMonitor()
    }

    /// Saves and closes the launcher. The app keeps running in the menu bar.
    func hide() {
        guard store.isShown else { return }
        store.cancelDrag()
        store.isShown = false
        store.saveNow()
        removeMonitor()
        gestureBlocker.isBlocking = false
        if windowIsFullScreen { onFullScreen(false) }
        guard let window else { return }
        guard windowIsFullScreen else { window.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.16
            window.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // It may have been opened again while fading out.
                guard let self, !self.store.isShown else { return }
                window.orderOut(nil)
            }
        }
    }

    /// Opening an app closes the full-screen launcher. In window mode there's nothing to get out of the way of.
    private func dismiss() { if windowIsFullScreen { hide() } }

    /// Applies a change between full screen and window mode.
    func modeChanged() {
        guard window != nil, windowIsFullScreen == isWindowed else { return }
        let wasShown = store.isShown
        hide()
        window?.orderOut(nil)
        window = nil
        if wasShown { show() }
    }

    /// Builds the full-screen panel or the test window, whichever the settings call for.
    private func makeWindow() {
        window?.orderOut(nil)
        let fullScreen = !isWindowed
        let window: NSWindow
        if fullScreen {
            // Non-activating: the app you were using stays active and gets focus back afterwards.
            let panel = LauncherPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.isMovable = false
            panel.hasShadow = false
            panel.animationBehavior = .none
            panel.onCancel = { [weak self] in self?.stepBackOrHide() }
            window = panel
        } else {
            window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1120, height: 740),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.contentMinSize = CGSize(width: 760, height: 560)
            window.collectionBehavior = [.fullScreenNone]
            window.center()
        }
        window.title = "LaunchStation"
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        window.delegate = self

        let backdrop = NSView()
        if Options.current.demoBackdrop {
            let gradient = NSHostingView(rootView: LinearGradient(colors: [Color(red: 0.86, green: 0.30, blue: 0.24), Color(red: 0.36, green: 0.12, blue: 0.40), Color(red: 0.12, green: 0.10, blue: 0.32)],
                                                              startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
            gradient.sizingOptions = []
            gradient.autoresizingMask = [.width, .height]
            backdrop.addSubview(gradient)
        } else {
            let blur = NSVisualEffectView()
            blur.material = .fullScreenUI
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.autoresizingMask = [.width, .height]
            backdrop.addSubview(blur)
            self.blur = blur
        }
        let host = NSHostingView(rootView: LauncherView(store: store).ignoresSafeArea())
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        backdrop.addSubview(host)
        window.contentView = backdrop
        host.frame = backdrop.bounds
        self.window = window
        windowIsFullScreen = fullScreen
        store.isFullScreen = fullScreen
    }

    // MARK: Window delegate

    func windowDidResignKey(_ notification: Notification) {
        // Command-Tab, Spotlight or a click on another display.
        if windowIsFullScreen { hide() }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { hide(); return false }

    // MARK: Events

    /// Sees keys and scrolling before the search field does. Only installed while the launcher is open.
    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel, .leftMouseDown, .leftMouseUp]) { [weak self] event in
            guard let self, let window = self.window else { return event }
            if event.type == .leftMouseDown || event.type == .leftMouseUp {
                if event.window === window { self.store.noteMouse(event) }
                return event
            }
            // Keys sent by assistive or automation software may not name a window.
            guard event.window === window || (event.window == nil && event.type == .keyDown && window.isKeyWindow) else { return event }
            return (event.type == .keyDown ? self.key(event) : self.scroll(event)) ? nil : event
        }
    }

    /// Undoes `installMonitor`.
    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// What Escape does: closes the innermost thing that is open.
    private func stepBackOrHide() { if !store.stepBack() { hide() } }

    /// Returns true when the key was used.
    private func key(_ event: NSEvent) -> Bool {
        let editor = window?.firstResponder as? NSTextView
        // Arrows and Return belong to the input method while it is composing.
        if editor?.hasMarkedText() == true { return false }
        let command = event.modifierFlags.contains(.command)
        if store.isRenaming {
            guard event.keyCode == 53 else { return false }
            window?.makeFirstResponder(nil)
            return true
        }
        let columns = store.openFolder.map { LauncherMetrics.folderColumns($0.apps.count) } ?? store.preferences.grid.columns
        switch event.keyCode {
        case 53: // Escape
            stepBackOrHide()
        case 36, 76: // Return, Enter
            guard store.selection != nil else { return false }
            // Holding Return down opens one app, not whatever comes next.
            if event.isARepeat { return true }
            store.activateSelection()
        case 123: command ? store.turnPage(-1) : store.moveSelection(.left, folderColumns: columns)
        case 124: command ? store.turnPage(1) : store.moveSelection(.right, folderColumns: columns)
        case 125: store.moveSelection(.down, folderColumns: columns)
        case 126: store.moveSelection(.up, folderColumns: columns)
        case 116: store.turnPage(-1) // Page Up
        case 121: store.turnPage(1) // Page Down
        case 43 where command: store.onShowSettings()
        case 13 where command: hide()
        default: return false
        }
        return true
    }

    /// Turns pages with a trackpad or wheel. Returns true when the event was used.
    private func scroll(_ event: NSEvent) -> Bool {
        guard !store.isSearching, !store.isCustomizing, store.openFolderID == nil, store.drag == nil else {
            // Something opened in the middle of a swipe. Without this the page would stay half turned.
            if swiping { swiping = false; store.pager.settle() }
            return false
        }
        guard let width = window?.frame.width, width > 0 else { return false }
        // A mouse wheel has no phases: turn one page per notch, but not per event.
        if event.phase.isEmpty && event.momentumPhase.isEmpty {
            let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
            if abs(delta) > 0.5, Date.now.timeIntervalSince(lastWheelTurn) > 0.3 {
                lastWheelTurn = .now
                store.turnPage(delta < 0 ? 1 : -1)
            }
            return true
        }
        if event.phase.contains(.began) { swiping = true; rawPull = 0; velocity = 0 }
        if swiping, event.phase.contains(.changed) || event.phase.contains(.began) {
            let step = -event.scrollingDeltaX / width * 1.6
            rawPull += step
            velocity = velocity * 0.5 + step * 60 * 0.5
            store.pager.pull = store.resisted(rawPull)
        }
        if swiping, event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            swiping = false
            store.finishSwipe(velocity: event.phase.contains(.cancelled) ? 0 : velocity)
        }
        return true
    }
    private var rawPull: CGFloat = 0
    private var velocity: CGFloat = 0
}
