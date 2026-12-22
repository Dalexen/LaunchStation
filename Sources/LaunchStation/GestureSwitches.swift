import AppKit
import IconBridge
import LaunchStationCore

/// macOS's own trackpad gestures, each of which can be switched off.
enum SystemGesture: String, CaseIterable {
    /// Pinching for Siri and Apps. In macOS 27 these are one window, opened by Spotlight.
    case siri
    case missionControl, appExpose, desktop
}

/// Switches macOS gestures off while they would get in LaunchStation's way, and back on afterwards.
///
/// These are the switches in System Settings → Trackpad → More Gestures, so no permission is needed and they can
/// always be changed there. What was on is written down first. If LaunchStation is ever cut off
/// before it can tidy up, it does so the next time it starts.
@MainActor final class GestureSwitches {
    /// Where the switches really are. Tests use a pretend one.
    struct Backend {
        /// The switch's own value, or nil if it was never touched.
        var read: (SystemGesture) -> Bool?
        /// Nil puts back the default.
        var write: (SystemGesture, Bool?) -> Void
    }

    private let backend: Backend
    private let journal: UserDefaults
    private static let key = "gesturesSwitchedOff"

    /// Off for as long as LaunchStation runs with a gesture of its own that macOS also uses.
    private var whileRunning = Set<SystemGesture>()
    /// Off while the launcher covers the screen.
    private var whileOpen = Set<SystemGesture>()
    private var pending: Task<Void, Never>?

    init(backend: Backend = .system, journal: UserDefaults = .standard) {
        self.backend = backend
        self.journal = journal
    }

    /// Takes effect for the opening gesture. A pinch, either way, is also Siri's.
    func use(_ gesture: TrackpadGesture?) {
        whileRunning = gesture == .pinchIn || gesture == .pinchOut ? [.siri] : []
        apply()
    }

    /// Mission Control, App Exposé and the desktop can't start behind an open launcher.
    var isLauncherOpen = false {
        didSet {
            guard isLauncherOpen != oldValue else { return }
            pending?.cancel()
            if isLauncherOpen { whileOpen = [.missionControl, .appExpose, .desktop]; apply(); return }
            pending = Task {
                // The swipe that closed the launcher may still be under way, and isn't meant for macOS.
                try? await Task.sleep(for: .seconds(0.7))
                guard !Task.isCancelled else { return }
                whileOpen = []
                apply()
            }
        }
    }

    /// Puts everything back, before quitting.
    func restore() {
        pending?.cancel()
        whileOpen = []
        whileRunning = []
        apply()
    }

    /// Switches off what should be off, and restores the rest. The journal holds each switch's value from before.
    private func apply() {
        var saved = journal.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        for gesture in SystemGesture.allCases {
            let name = gesture.rawValue
            if whileRunning.contains(gesture) || whileOpen.contains(gesture) {
                let value = backend.read(gesture)
                if saved[name] != nil {
                    // Left over from a run that was cut off, and since switched on again.
                    if value != false { backend.write(gesture, false) }
                    continue
                }
                // Someone who has switched it off themselves keeps it that way.
                guard value != false else { continue }
                saved[name] = value == nil ? "default" : "on"
                journal.set(saved, forKey: Self.key)
                backend.write(gesture, false)
            } else if let value = saved.removeValue(forKey: name) {
                backend.write(gesture, value == "default" ? nil : true)
                journal.set(saved, forKey: Self.key)
            }
        }
    }
}

extension GestureSwitches.Backend {
    @MainActor static let system = Self(
        read: { gesture in
            if gesture == .siri { return CFPreferencesCopyAppValue(spotlightKey, spotlight) as? Bool }
            guard let key = dockKeys[gesture] else { return nil }
            return (IBDockPreferences([key])?[key] as? NSNumber)?.boolValue
        },
        write: { gesture, value in
            if gesture == .siri {
                // Spotlight watches this setting and takes it up at once.
                CFPreferencesSetAppValue(spotlightKey, value as CFPropertyList?, spotlight)
                CFPreferencesAppSynchronize(spotlight)
                // The switch System Settings uses, under its names in macOS 27 and 26.
                for key in ["showSpotlightGestureEnabled", "showLaunchpadGestureEnabled"] { IBSetDockPreferences([key: NSNumber(value: value ?? true)]) }
            } else if let key = dockKeys[gesture] {
                IBSetDockPreferences([key: NSNumber(value: value ?? true)])
            }
        })

    private static var spotlight: CFString { "com.apple.Spotlight" as CFString }
    private static var spotlightKey: CFString { "trackpadAppBrowseEnabled" as CFString }
    private static let dockKeys: [SystemGesture: String] = [
        .missionControl: "showMissionControlGestureEnabled", .appExpose: "showAppExposeGestureEnabled", .desktop: "showDesktopGestureEnabled",
    ]
}
