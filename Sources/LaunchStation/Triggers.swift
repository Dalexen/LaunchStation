import AppKit
import Carbon.HIToolbox
import IconBridge
import IOKit
import LaunchStationCore

/// A system-wide keyboard shortcut.
@MainActor final class HotkeyCenter {
    var action: () -> Void = {}
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Returns false if the shortcut can't be used.
    @discardableResult func register(_ hotkey: Hotkey?) -> Bool {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        guard let hotkey else { return true }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
                MainActor.assumeIsolated { Unmanaged<HotkeyCenter>.fromOpaque(context!).takeUnretainedValue().action() }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        return RegisterEventHotKey(hotkey.keyCode, hotkey.modifiers, EventHotKeyID(signature: 0x4C53_544E, id: 1),
                                   GetApplicationEventTarget(), 0, &reference) == noErr
    }

    /// The shortcut for a key press, or nil if it lacks a modifier that makes it safe to use everywhere.
    static func hotkey(from event: NSEvent) -> Hotkey? {
        let flags = event.modifierFlags
        let isFunctionKey = event.specialKey.map { (NSEvent.SpecialKey.f1.rawValue...NSEvent.SpecialKey.f35.rawValue).contains($0.rawValue) } ?? false
        guard isFunctionKey || !flags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        var modifiers = 0, label = ""
        if flags.contains(.control) { modifiers |= controlKey; label += "⌃" }
        if flags.contains(.option) { modifiers |= optionKey; label += "⌥" }
        if flags.contains(.shift) { modifiers |= shiftKey; label += "⇧" }
        if flags.contains(.command) { modifiers |= cmdKey; label += "⌘" }
        let special: [UInt16: String] = [49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟"]
        if isFunctionKey, let key = event.specialKey {
            label += "F\(key.rawValue - NSEvent.SpecialKey.f1.rawValue + 1)"
        } else {
            label += special[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? "?"
        }
        return Hotkey(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers), label: label)
    }
}

/// Watches the trackpad for four-finger gestures.
@MainActor final class GestureCenter {
    private var trackpad: IBTrackpad?
    private var port: IONotificationPortRef?
    private var restart: Task<Void, Never>?
    private(set) var trackpads = 0

    /// Touches arrive on another thread, so the recognizer is only ever used there, behind a lock.
    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var recognizer = GestureRecognizer()
        var hadHand = false
    }

    /// Four or more fingers have come down, or have just lifted.
    var onHand: (Bool) -> Void = { _ in }

    /// Leads back here from the touch thread.
    @MainActor private final class Hand { weak var center: GestureCenter?; func call(_ isDown: Bool) { center?.onHand(isDown) } }

    init(action: @escaping @MainActor (TrackpadGesture) -> Void) {
        let box = Box(), hand = Hand()
        trackpad = IBTrackpad { touches, count, time in
            let list = (0..<count).map { Touch(id: Int(touches[$0].identifier), x: Double(touches[$0].x), y: Double(touches[$0].y)) }
            let (gesture, hasHand, handChanged) = box.lock.withLock {
                let hasHand = list.count >= 4, changed = hasHand != box.hadHand
                box.hadHand = hasHand
                return (box.recognizer.feed(list, at: time), hasHand, changed)
            }
            if handChanged { DispatchQueue.main.async { MainActor.assumeIsolated { hand.call(hasHand) } } }
            guard let gesture else { return }
            if Options.current.logGestures { NSLog("LaunchStation: gesture %@", gesture.rawValue) }
            DispatchQueue.main.async { MainActor.assumeIsolated { action(gesture) } }
        }
        hand.center = self
        // Trackpads stop reporting after sleep, and Magic Trackpads come and go.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartSoon() }
        }
        watchDevices()
    }

    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            if isEnabled { trackpads = trackpad?.start() ?? 0 } else { trackpad?.stop(); trackpads = 0 }
        }
    }

    /// Reconnects to the trackpads once the hardware has settled.
    private func restartSoon() {
        restart?.cancel()
        restart = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled, isEnabled { trackpads = trackpad?.start() ?? 0 }
        }
    }

    /// Notices trackpads being connected.
    private func watchDevices() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        var iterator: io_iterator_t = 0
        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("AppleMultitouchDevice"), { context, iterator in
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            MainActor.assumeIsolated { Unmanaged<GestureCenter>.fromOpaque(context!).takeUnretainedValue().restartSoon() }
        }, Unmanaged.passUnretained(self).toOpaque(), &iterator)
        // Emptying the iterator arms the notification.
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }

    /// What macOS itself does with the same gesture, if anything.
    static func conflict(for gesture: TrackpadGesture) -> String? {
        func isOn(_ key: String, _ domain: String = "com.apple.AppleMultitouchTrackpad", default fallback: Bool) -> Bool {
            CFPreferencesAppSynchronize(domain as CFString)
            guard let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? NSNumber else { return fallback }
            return value.intValue != 0
        }
        let vertical = isOn("TrackpadFourFingerVertSwipeGesture", default: true)
        let horizontal = isOn("TrackpadFourFingerHorizSwipeGesture", default: true)
        let pinch = isOn("TrackpadFourFingerPinchGesture", default: true)
        // Pinching in isn't listed: `GestureSwitches` turns that one off.
        return switch gesture {
        case .swipeUp where vertical && isOn("showMissionControlGestureEnabled", "com.apple.dock", default: true): "Mission Control"
        case .swipeDown where vertical && isOn("showAppExposeGestureEnabled", "com.apple.dock", default: false): "App Exposé"
        case .swipeLeft where horizontal, .swipeRight where horizontal: "switching between full-screen apps"
        case .pinchOut where pinch && isOn("showDesktopGestureEnabled", "com.apple.dock", default: true): "showing the desktop"
        default: nil
        }
    }
}
