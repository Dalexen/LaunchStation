import AppKit
import ApplicationServices
import LaunchStationCore

/// Keeps swipes between Spaces from working behind the launcher. An extra for people who give the Accessibility
/// permission; `GestureSwitches` takes care of Mission Control without it.
///
/// macOS sends those trackpad swipes to the Dock as events. An event tap can drop them, which needs
/// the Accessibility permission. It listens for that one kind of event and only while the launcher is open.
@MainActor final class SystemGestureBlocker {
    /// The private event type for the Dock's swipes, and the field that holds a gesture's phase.
    private nonisolated static let dockSwipe: UInt32 = 30
    private nonisolated static let phaseField = CGEventField(rawValue: 132)!

    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own request, which leads to System Settings.
    static func requestPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    private var tap: CFMachPort?
    private var filter = SwipeFilter()

    /// True while the launcher covers the screen.
    var isBlocking = false {
        didSet {
            guard isBlocking != oldValue else { return }
            filter.isBlocking = isBlocking
            if isBlocking { start() } else { stopIfIdle() }
        }
    }

    /// Creates the event tap if it is allowed and missing, and switches it on.
    private func start() {
        if tap == nil, Self.isAllowed {
            tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                    eventsOfInterest: CGEventMask(1) << CGEventMask(Self.dockSwipe), callback: { _, type, event, context in
                let blocker = Unmanaged<SystemGestureBlocker>.fromOpaque(context!).takeUnretainedValue()
                let kind = type.rawValue, phase = event.getIntegerValueField(SystemGestureBlocker.phaseField)
                // The tap's source is on the main run loop.
                let drop = MainActor.assumeIsolated { blocker.shouldDrop(kind: kind, phase: phase) }
                return drop ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
            if let tap { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes) }
        }
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Switches the tap off, unless a swipe is still being dropped.
    private func stopIfIdle() {
        guard let tap, !filter.isBlocking, !filter.isDropping else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
    }

    /// Decides about one event. True keeps it from the Dock.
    private func shouldDrop(kind: UInt32, phase: Int64) -> Bool {
        guard kind == Self.dockSwipe else {
            // macOS switches a tap off if it once responds slowly.
            if isBlocking, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let drop = filter.feed(phase: phase)
        if Options.current.logGestures { NSLog("LaunchStation: system swipe, phase %lld, %@", phase, drop ? "blocked" : "allowed") }
        stopIfIdle()
        return drop
    }
}

/// Knows whether Mission Control or App Exposé is on screen.
@MainActor final class MissionControlWatcher {
    private var observer: AXObserver?
    private var dock: pid_t = 0
    /// When the Dock said it opened, or nil once it says it closed.
    private var announced: Date?
    /// How long to believe the Dock when the window list disagrees. If a closing message ever went
    /// missing, the gesture would otherwise stop working for good.
    private static let trust: TimeInterval = 30

    /// The Dock announces both to assistive apps, if LaunchStation has the Accessibility permission.
    func start() {
        guard AXIsProcessTrusted(), let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier,
              pid != dock || observer == nil else { return }
        var created: AXObserver?
        let result = AXObserverCreate(pid, { _, _, name, context in
            let open = name as String != "AXExposeExit"
            let watcher = Unmanaged<MissionControlWatcher>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.announced = open ? .now : nil }
        }, &created)
        guard result == .success, let created else { return }
        let element = AXUIElementCreateApplication(pid)
        for name in ["AXExposeShowAllWindows", "AXExposeShowFrontWindows", "AXExposeExit"] {
            AXObserverAddNotification(created, element, name as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        dock = pid
        announced = nil
    }

    var isOpen: Bool {
        // The Dock restarts now and then, and permission can arrive while the app is running.
        start()
        if let announced, Date.now.timeIntervalSince(announced) < Self.trust { return true }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return MissionControl.isOpen(windows: windows, screens: NSScreen.screens.map(\.frame.size))
    }
}
