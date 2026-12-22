import AppKit
import LaunchStationCore
import ServiceManagement
import SwiftUI

/// The Settings window.
struct SettingsView: View {
    @Bindable var store: Store
    let hotkeys: HotkeyCenter

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings(store: store, hotkeys: hotkeys) }
            Tab("Appearance", systemImage: "paintbrush") {
                Form { ThemeControls(store: store) }.formStyle(.grouped)
            }
            Tab("Icon Packs", systemImage: "square.stack.3d.up") { PackSettings(store: store) }
            Tab("Gesture", systemImage: "hand.draw") { GestureSettings(store: store) }
            Tab("Hidden Apps", systemImage: "eye.slash") { HiddenSettings(store: store) }
            Tab("Layout", systemImage: "square.grid.3x3") { LayoutSettings(store: store) }
        }
        .padding(.top, 10)
        .frame(width: 580, height: 480)
    }
}

/// Opening at login, the shortcut and window mode.
private struct GeneralSettings: View {
    @Bindable var store: Store
    let hotkeys: HotkeyCenter
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setLogin))
                if let loginError { Text(loginError).foregroundStyle(.red).font(.callout) }
            } footer: {
                Text("LaunchStation has to be running for the gesture and shortcut to work.")
            }
            Section("Keyboard shortcut") {
                LabeledContent("Open LaunchStation") { HotkeyRecorder(store: store, hotkeys: hotkeys) }
            }
            Section {
                Toggle("Open in a window", isOn: $store.preferences.windowed).disabled(Options.current.windowed)
            } footer: {
                Text(Options.current.windowed ? "This copy was started with --windowed, so it always opens in a window." : "Uses an ordinary window instead of the whole screen.")
            }
        }
        .formStyle(.grouped)
    }

    /// Registers or removes the login item, then shows what macOS made of it.
    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// A button that records the next key press as the shortcut.
private struct HotkeyRecorder: View {
    @Bindable var store: Store
    let hotkeys: HotkeyCenter
    @State private var monitor: Any?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Button(monitor != nil ? "Type a shortcut…" : store.preferences.hotkey?.label ?? "Record Shortcut") {
                    monitor == nil ? start() : stop()
                }
                if store.preferences.hotkey != nil, monitor == nil {
                    Button { store.preferences.hotkey = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove shortcut")
                }
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.red) }
        }
        .onDisappear(perform: stop)
        // Closing the window doesn't make its content disappear, and recording swallows every key.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    /// Listens for the next key press.
    private func start() {
        problem = nil
        // Otherwise pressing the current shortcut opens the launcher instead of being recorded.
        hotkeys.register(nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            guard let hotkey = HotkeyCenter.hotkey(from: event) else {
                problem = "Include ⌘, ⌥ or ⌃."
                return nil
            }
            if hotkeys.register(hotkey) {
                store.preferences.hotkey = hotkey
                problem = nil
            } else {
                problem = "\(hotkey.label) is already in use."
            }
            stop()
            return nil
        }
    }

    /// Stops listening and puts the saved shortcut back to work.
    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        hotkeys.register(store.preferences.hotkey)
    }
}

/// Choosing the gesture, with warnings about what macOS does with it.
private struct GestureSettings: View {
    @Bindable var store: Store
    @State private var isAllowed = SystemGestureBlocker.isAllowed
    private static let names: [TrackpadGesture: String] = [
        .swipeDown: "Swipe down", .swipeUp: "Swipe up", .swipeLeft: "Swipe left", .swipeRight: "Swipe right", .pinchIn: "Pinch in", .pinchOut: "Spread",
    ]

    var body: some View {
        let gesture = store.preferences.gesture
        Form {
            Section {
                Toggle("Open with four fingers", isOn: $store.preferences.gestureEnabled)
                Picker("Gesture", selection: $store.preferences.gesture) {
                    ForEach(TrackpadGesture.allCases, id: \.self) { Text(Self.names[$0]!).tag($0) }
                }
                .disabled(!store.preferences.gestureEnabled)
            } footer: {
                Text("\(Self.names[gesture.opposite]!) with four fingers closes it."
                     + (gesture == .pinchIn || gesture == .pinchOut ? " macOS uses the same pinch for Siri and Apps, so LaunchStation turns that off while it’s running." : ""))
            }
            Section {
                LabeledContent("Also block switching Spaces") {
                    if isAllowed { Text("On") } else { Button("Allow…") { SystemGestureBlocker.requestPermission() } }
                }
            } footer: {
                Text("Mission Control and App Exposé are already blocked while LaunchStation is open. "
                     + (isAllowed ? "So are swipes between Spaces." : "Swipes between Spaces need the Accessibility permission, which is optional."))
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in isAllowed = SystemGestureBlocker.isAllowed }
            if store.preferences.gestureEnabled, let conflict = GestureCenter.conflict(for: gesture) {
                Section {
                    Label("macOS also uses this gesture for \(conflict), so both will happen. Switch that gesture to three fingers, or turn it off, in Trackpad settings.", systemImage: "exclamationmark.triangle")
                    Button("Open Trackpad Settings…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension")!)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The hidden apps, each with a way back.
private struct HiddenSettings: View {
    @Bindable var store: Store

    var body: some View {
        Form {
            Section { Toggle("Include hidden apps in search", isOn: $store.preferences.searchHidden) }
            Section {
                if store.layout.hidden.isEmpty {
                    Text("No hidden apps. To hide one, right-click it in LaunchStation and choose Hide.").foregroundStyle(.secondary)
                }
                ForEach(store.layout.hidden, id: \.self) { id in
                    HStack {
                        AppIcon(store: store, id: id, size: 28)
                        Text(store.name(id))
                        Spacer()
                        Button("Unhide") { store.unhide(id) }
                    }
                }
            } header: {
                HStack {
                    Text("Hidden apps")
                    Spacer()
                    if store.layout.hidden.count > 1 { Button("Unhide All") { store.unhideAll() }.font(.callout) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The installed icon packs, with ways to add, remove and make them.
private struct PackSettings: View {
    @Bindable var store: Store

    var body: some View {
        Form {
            Section {
                if store.packs.packs.isEmpty {
                    Text("No icon packs yet. Add one, or create a starter pack to make your own.").foregroundStyle(.secondary)
                }
                ForEach(store.packs.packs) { installed in
                    HStack(spacing: 10) {
                        PackSamples(store: store, installed: installed)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(installed.pack.name)
                            Text(detail(installed.pack)).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        if store.preferences.theme.packID == installed.id {
                            Button("Stop Using") { store.preferences.theme.pack = IconTheme.appIcons }
                        } else {
                            Button("Use") { store.preferences.theme.pack = installed.id }
                        }
                        if !installed.isBuiltIn { Button("Remove", role: .destructive) { store.removePack(installed) } }
                    }
                }
            } header: { Text("Installed") } footer: {
                Text("Apps a pack doesn’t cover keep their own icon, reshaped to fit in if the pack asks for it.")
            }
            Section {
                HStack {
                    Button("Add Icon Pack…") { store.addPack() }
                    Button("Create a Starter Pack…") { store.createStarterPack() }
                    Spacer()
                    Link("How to Make One", destination: URL(string: "https://github.com/Dalexen/LaunchStation/blob/main/docs/ICON-PACKS.md")!)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func detail(_ pack: IconPack) -> String {
        [pack.author, "\(pack.icons.count) \(pack.icons.count == 1 ? "icon" : "icons")", pack.about].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The first few icons of a pack.
private struct PackSamples: View {
    let store: Store
    let installed: PackLibrary.Installed
    @State private var images: [CGImage] = []

    var body: some View {
        HStack(spacing: 0) {
            ForEach(images.indices, id: \.self) { Image(decorative: images[$0], scale: 2).resizable().frame(width: 34, height: 34) }
        }
        .frame(width: 102, height: 34, alignment: .leading)
        .task(id: store.packs.revision) {
            let art = Array(store.packs.allArt(in: installed).prefix(3))
            images = await Task.detached { art.compactMap { PackRenderer.render($0, look: IconLook(kind: .color, dark: false), pixels: 68, original: { _ in nil }) } }.value
        }
    }
}

/// Grid size, backup and reset.
private struct LayoutSettings: View {
    @Bindable var store: Store

    var body: some View {
        Form {
            Section("Grid") {
                Stepper("Columns: \(store.preferences.grid.columns)", value: $store.preferences.grid.columns, in: GridSize.columnRange)
                Stepper("Rows: \(store.preferences.grid.rows)", value: $store.preferences.grid.rows, in: GridSize.rowRange)
            }
            Section {
                HStack {
                    Button("Export Layout…") { store.exportLayout() }
                    Button("Import Layout…") { store.importLayout() }
                }
            } header: { Text("Backup") } footer: {
                Text("A layout file holds your pages, folders, hidden apps, grid size and icon style.")
            }
            Section {
                HStack {
                    Button("Sort by Name") { store.sortByName() }
                    Button("Reset Layout…", role: .destructive) { store.confirmReset() }
                }
            }
        }
        .formStyle(.grouped)
    }
}
