import AppKit
import LaunchStationCore
import Observation

/// Horizontal page position, apart from the store so swiping only moves the page strip.
@MainActor @Observable final class Pager {
    /// Offset in pages while a swipe is under way.
    var pull: CGFloat = 0 { didSet { isSettling = false } }
    /// The swipe has ended and the page should glide into place.
    @ObservationIgnored private(set) var isSettling = false

    func settle() {
        pull = 0
        isSettling = true
    }
}

@MainActor @Observable final class JiggleClock {
    private(set) var time = 0.0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored var isRunning = false {
        didSet {
            guard isRunning != oldValue else { return }
            task?.cancel()
            task = isRunning ? Task { [weak self] in
                while !Task.isCancelled {
                    self?.time = Date.now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)
                    try? await Task.sleep(for: .milliseconds(33))
                }
            } : nil
        }
    }
}

struct DragState: Equatable {
    var item: LayoutItem
    /// Pointer position in the launcher.
    var location: CGPoint
    /// Set while reordering inside a folder.
    var folderID: String?
}

@MainActor @Observable final class Store {
    // Saved
    private(set) var layout = Layout()
    var preferences = Preferences() { didSet { if preferences != oldValue { preferencesChanged(from: oldValue) } } }

    // Installed
    private(set) var apps: [String: AppRecord] = [:]
    private(set) var isLoaded = false

    // On screen
    var page = 0
    var query = "" { didSet { if query != oldValue { runSearch() } } }
    private(set) var results: [AppRecord] = []
    var openFolderID: String?
    var selection: String?
    var isEditing = false { didSet { clock.isRunning = isEditing } }
    var isCustomizing = false
    var isRenaming = false
    var isShown = false
    var opening = Opening.done
    var isFullScreen = false
    var systemDark = false
    let pager = Pager()
    let clock = JiggleClock()

    // Dragging
    private(set) var drag: DragState?
    private(set) var preview: Layout?
    /// The item that will become or receive a folder on drop.
    private(set) var dropTarget: String?
    private var base: Layout?
    private var dwell: (key: String, task: Task<Void, Never>)?
    /// Where a drop lands if it comes before the hover delay is up.
    private var quickDrop: (page: Int, slot: Int)?
    private(set) var lastDragEnd = Date.distantPast
    /// A page is being dragged with the mouse.
    @ObservationIgnored var isPanning = false { didSet { if !isPanning { lastDragEnd = .now } } }

    /// Closes the launcher after an app opens or a panel needs the screen.
    @ObservationIgnored var onDismiss: () -> Void = {}
    @ObservationIgnored var backgroundClicked: () -> Void = {}
    @ObservationIgnored var onAppsChanged: () -> Void = {}
    @ObservationIgnored var onShowSettings: () -> Void = {}
    @ObservationIgnored var onPreferencesChanged: (Preferences) -> Void = { _ in }
    @ObservationIgnored private var resized: (source: Layout, result: Layout)?
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? Options.current.dataDirectory
            ?? URL.applicationSupportDirectory.appending(path: "LaunchStation", directoryHint: .isDirectory)
        if let saved: Preferences = load("preferences.json") { preferences = saved }
        if var saved: Layout = load("layout.json") { saved.sanitize(); layout = saved }
    }

    var capacity: Int { preferences.grid.capacity }
    /// What the grid shows: the arrangement being dragged, or the saved one.
    var shown: Layout { preview ?? layout }
    var pageCount: Int { max(1, shown.pages.count) }
    var look: IconLook { IconLook(theme: preferences.theme, systemDark: systemDark) }
    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    var openFolder: Folder? { openFolderID.flatMap { shown.folder($0) } }

    func name(_ id: String) -> String {
        apps[id]?.name ?? ((id as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    // MARK: Files

    private func url(_ name: String) -> URL { directory.appending(path: name) }

    private func load<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            // Keep the unreadable file rather than overwrite someone's layout.
            let copy = url(name + ".damaged")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.moveItem(at: url(name), to: copy)
            NSLog("LaunchStation: could not read %@: %@", name, String(describing: error))
            return nil
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if isLoaded { try encoder.encode(layout).write(to: url("layout.json"), options: .atomic) }
            try encoder.encode(preferences).write(to: url("preferences.json"), options: .atomic)
        } catch {
            NSLog("LaunchStation: could not save: %@", error.localizedDescription)
        }
    }

    private func preferencesChanged(from old: Preferences) {
        if preferences.grid != old.grid {
            // Refit from the layout as it was before resizing began, so trying a smaller grid and
            // going back doesn't leave the pages scattered.
            let source = resized.flatMap { $0.result == layout ? $0.source : nil } ?? layout
            layout = source
            layout.normalize(capacity: capacity)
            resized = (source, layout)
            clampPage()
        }
        if preferences.searchHidden != old.searchHidden { runSearch() }
        scheduleSave()
        onPreferencesChanged(preferences)
    }

    // MARK: Apps

    func start() {
        refresh()
        watcher = FolderWatcher(paths: AppScanner.roots) { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        Task {
            let found = await Task.detached(priority: .userInitiated) { AppScanner.scan() }.value
            // Rearranging under someone's pointer would drop the item in the wrong place.
            while drag != nil { try? await Task.sleep(for: .milliseconds(300)) }
            update(installed: found)
        }
    }

    func update(installed found: [AppRecord]) {
        guard !found.isEmpty else { return }
        apps = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        var next = layout
        if next.pages.joined().isEmpty && next.hidden.isEmpty {
            next = .initial(for: found, capacity: capacity)
        } else {
            next.reconcile(installed: found, capacity: capacity)
        }
        isLoaded = true
        commit(next)
        runSearch()
    }

    private func commit(_ next: Layout) {
        if next != layout { layout = next; scheduleSave() }
        clampPage()
        if let id = openFolderID, next.folder(id) == nil { openFolderID = nil }
    }

    /// Replaces the layout outright, for tests.
    func importForTest(_ next: Layout) { commit(next) }

    private func clampPage() { page = min(max(0, page), pageCount - 1) }

    func launch(_ id: String) {
        guard Date.now.timeIntervalSince(lastDragEnd) > 0.15 else { return }
        open(id)
        onDismiss()
    }

    /// Replaceable so tests never open real apps.
    @ObservationIgnored var open: (String) -> Void = { id in
        if Options.current.noLaunch { NSLog("LaunchStation: would open %@", id); return }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: id), configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            Task { @MainActor in NSAlert(error: error).runModal() }
        }
    }

    func reveal(_ id: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: id)])
        onDismiss()
    }

    // MARK: Edits

    private func edit(_ change: (inout Layout) -> Void) {
        var next = layout
        change(&next)
        commit(next)
    }

    func hide(_ id: String) { edit { $0.hide(app: id, capacity: capacity) }; runSearch() }
    func unhide(_ id: String) { edit { $0.unhide(app: id, capacity: capacity) }; runSearch() }
    func unhideAll() { for id in layout.hidden { unhide(id) } }
    func rename(folder id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        edit { $0.update(folder: id) { $0.name = name } }
    }
    func ungroup(_ id: String) { openFolderID = nil; edit { $0.ungroup(folder: id, capacity: capacity) } }
    func sortByName() { edit { $0.sortByName(apps.mapValues(\.name), capacity: capacity) }; page = 0 }
    func resetLayout() {
        edit { $0 = .initial(for: Array(apps.values), capacity: capacity) }
        page = 0
        runSearch()
    }

    func exportData() throws -> Data {
        try LayoutDocument(layout: layout, installed: Array(apps.values), grid: preferences.grid, theme: preferences.theme).encoded()
    }

    /// Returns the names of apps in the file that aren't installed here.
    func importData(_ data: Data) throws -> [String] {
        let document = try LayoutDocument.decode(data)
        let result = document.resolved(installed: Array(apps.values))
        openFolderID = nil
        // The grid must change first, or the old size would reflow the new layout.
        preferences.grid = document.grid
        preferences.theme = document.theme
        commit(result.layout)
        page = 0
        runSearch()
        return result.missing
    }

    // MARK: Search

    private func runSearch() {
        let hidden = Set(layout.hidden)
        let pool = preferences.searchHidden ? Array(apps.values) : apps.values.filter { !hidden.contains($0.id) }
        results = AppSearch.rank(query, in: pool)
        if isSearching {
            openFolderID = nil
            selection = results.first?.id
        } else {
            selection = nil
        }
    }

    // MARK: Showing

    func willShow() {
        query = ""
        openFolderID = nil
        selection = nil
        opening = .waiting
        isEditing = false
        isCustomizing = false
        isRenaming = false
        isPanning = false
        lastDragEnd = .distantPast
        pager.pull = 0
        clampPage()
    }

    /// Steps back one level. Returns false when there is nothing left to close.
    func stepBack() -> Bool {
        if drag != nil { cancelDrag(); return true }
        if isCustomizing { isCustomizing = false; return true }
        if openFolderID != nil { openFolderID = nil; selection = nil; return true }
        if isEditing { isEditing = false; return true }
        if !query.isEmpty { query = ""; return true }
        return false
    }

    func turnPage(_ delta: Int) {
        page = min(max(0, page + delta), pageCount - 1)
        selection = nil
    }

    // MARK: Keyboard

    enum Direction { case left, right, up, down }

    func moveSelection(_ direction: Direction, folderColumns: Int) {
        if isSearching {
            step(direction, in: results.map(\.id), columns: preferences.grid.columns)
        } else if let folder = openFolder {
            step(direction, in: folder.apps, columns: folderColumns)
        } else {
            guard layout.pages.indices.contains(page) else { return }
            let items = layout.pages[page].map(\.id)
            if let current = selection.flatMap(items.firstIndex(of:)) {
                let column = current % preferences.grid.columns
                if direction == .right, current == items.count - 1 || column == preferences.grid.columns - 1, page < pageCount - 1 {
                    page += 1
                    selection = layout.pages[page].first?.id
                    return
                }
                if direction == .left, column == 0, page > 0 {
                    page -= 1
                    let previous = layout.pages[page]
                    selection = previous.isEmpty ? nil : previous[min(preferences.grid.columns, previous.count) - 1].id
                    return
                }
            }
            step(direction, in: items, columns: preferences.grid.columns)
        }
    }

    private func step(_ direction: Direction, in items: [String], columns: Int) {
        guard !items.isEmpty else { return }
        guard let current = selection.flatMap(items.firstIndex(of:)) else { selection = items[0]; return }
        let next = switch direction {
        case .left: current - 1
        case .right: current + 1
        case .up: current - columns
        case .down: min(current + columns, current / columns == (items.count - 1) / columns ? current : items.count - 1)
        }
        if items.indices.contains(next) { selection = items[next] }
    }

    func activateSelection() {
        guard let selection else { return }
        if selection.hasPrefix("folder:") {
            openFolderID = String(selection.dropFirst("folder:".count))
            self.selection = openFolder?.apps.first
        } else {
            launch(selection.hasPrefix("app:") ? String(selection.dropFirst("app:".count)) : selection)
        }
    }

    // MARK: Dragging

    func beginDrag(_ item: LayoutItem, folderID: String? = nil, at point: CGPoint) {
        selection = nil
        if let folderID {
            base = layout
            preview = layout
            drag = DragState(item: item, location: point, folderID: folderID)
        } else if let lifted = layout.lifting(itemID: item.id) {
            base = lifted.layout
            preview = layout
            drag = DragState(item: item, location: point)
        }
    }

    func dragOverGrid(at point: CGPoint, grid: GridMetrics, iconSize: CGFloat, width: CGFloat) {
        guard drag != nil, let base else { return }
        drag?.location = point
        quickDrop = nil
        let item = drag!.item

        // Holding at a screen edge turns the page. One new page may be added at the end.
        let edge = max(28, grid.frame.minX * 0.45)
        if point.x < edge || point.x > width - edge {
            let next = page + (point.x < edge ? -1 : 1)
            let limit = base.pages.last?.isEmpty == true ? base.pages.count - 1 : base.pages.count
            dropTarget = nil
            guard next >= 0, next <= limit else { cancelDwell(); return }
            wait("page\(next)", 0.55) { [self] in
                preview = base.inserting(item, page: next, index: .max, capacity: capacity)
                page = next
            }
            return
        }

        guard let slot = grid.slot(at: point, clamping: true), let preview, preview.pages.indices.contains(page) else { return }
        let items = preview.pages[page]
        if items.indices.contains(slot), items[slot].id != item.id {
            let target = items[slot], center = grid.center(slot)
            if !item.isFolder, hypot(point.x - center.x, point.y - center.y) < iconSize * 0.38 {
                if dropTarget == target.id { return }
                dropTarget = nil
                quickDrop = (page, slot)
                wait("onto" + target.id, 0.25) { [self] in dropTarget = target.id }
                return
            }
        }
        dropTarget = nil
        if preview.position(ofItem: item.id).map({ $0 == (page, min(slot, items.count - 1)) }) == true { cancelDwell(); return }
        let page = page
        quickDrop = (page, slot)
        wait("slot\(page).\(slot)", 0.12) { [self] in
            self.preview = base.inserting(item, page: page, index: slot, capacity: capacity)
        }
    }

    func dragOverFolder(at point: CGPoint, grid: GridMetrics, panel: CGRect) {
        guard let state = drag, let folderID = state.folderID, case .app(let id) = state.item else { return }
        drag?.location = point
        guard panel.insetBy(dx: -12, dy: -12).contains(point) else {
            wait("leave", 0.25) { [self] in
                guard let lifted = layout.lifting(app: id, fromFolder: folderID) else { return }
                base = lifted.layout
                preview = lifted.layout.inserting(lifted.item, page: page, index: .max, capacity: capacity)
                drag?.folderID = nil
                openFolderID = nil
            }
            return
        }
        guard let slot = grid.slot(at: point, clamping: true), let folder = preview?.folder(folderID),
              let current = folder.apps.firstIndex(of: id), current != min(slot, folder.apps.count - 1) else { cancelDwell(); return }
        wait("inner\(slot)", 0.1) { [self] in
            preview?.update(folder: folderID) {
                $0.apps.removeAll { $0 == id }
                $0.apps.insert(id, at: min(slot, $0.apps.count))
            }
        }
    }

    func endDrag() {
        guard let state = drag else { return }
        cancelDwell()
        var next = preview ?? layout
        if dropTarget == nil, state.folderID == nil, let quickDrop, let base {
            next = base.inserting(state.item, page: quickDrop.page, index: quickDrop.slot, capacity: capacity)
        }
        var newFolder: String?
        if let dropTarget, case .app(let id) = state.item, let base {
            let folderID = UUID().uuidString
            if let combined = base.combining(app: id, onto: dropTarget, folderName: "New Folder", newID: folderID) {
                next = combined
                if !dropTarget.hasPrefix("folder:") { newFolder = folderID }
            }
        }
        // Page numbers can shift when empty pages go, so follow the dropped item.
        next.normalize(capacity: capacity)
        clearDrag()
        commit(next)
        if state.folderID == nil, let at = next.position(ofItem: newFolder.map { "folder:" + $0 } ?? state.item.id) { page = at.page }
        if let newFolder { openFolderID = newFolder }
    }

    func cancelDrag() {
        guard drag != nil else { return }
        cancelDwell()
        clearDrag()
        clampPage()
    }

    private func clearDrag() {
        drag = nil
        preview = nil
        base = nil
        dropTarget = nil
        quickDrop = nil
        lastDragEnd = .now
    }

    /// Runs the action once the pointer has stayed on the same thing for a moment.
    private func wait(_ key: String, _ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        if dwell?.key == key { return }
        dwell?.task.cancel()
        dwell = (key, Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, drag != nil else { return }
            dwell = nil
            action()
        })
    }

    private func cancelDwell() {
        dwell?.task.cancel()
        dwell = nil
    }
}
