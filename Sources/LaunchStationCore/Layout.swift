import Foundation

/// An installed application. `id` is its path, which is unique on a machine.
public struct AppRecord: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var bundleID: String?
    /// The bundle's file name, searchable alongside the localized name.
    public var fileName: String
    /// Changes when the bundle changes, so icons can be refreshed after an update.
    public var stamp: Double

    public init(id: String, name: String, bundleID: String? = nil, fileName: String? = nil, stamp: Double = 0) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.fileName = fileName ?? name
        self.stamp = stamp
    }
}

/// A named group of apps on a page. Folders don't nest.
public struct Folder: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var apps: [String]

    public init(id: String = UUID().uuidString, name: String, apps: [String]) {
        self.id = id
        self.name = name
        self.apps = apps
    }
}

/// What can sit in one slot of a page.
public enum LayoutItem: Codable, Hashable, Identifiable, Sendable {
    case app(String)
    case folder(Folder)

    public var id: String {
        switch self {
        case .app(let id): "app:" + id
        case .folder(let folder): "folder:" + folder.id
        }
    }

    /// The app itself, or every app in the folder.
    public var appIDs: [String] {
        switch self {
        case .app(let id): [id]
        case .folder(let folder): folder.apps
        }
    }

    public var isFolder: Bool {
        if case .folder = self { true } else { false }
    }
}

/// Where an app sat before it was hidden or went missing, so it can go back.
public struct Slot: Codable, Hashable, Sendable {
    public var page: Int
    public var index: Int
    public var folderID: String?
    /// Counts up with each removal. Apps go back last out, first in, because each slot was measured
    /// after the earlier ones had closed up. Missing in layouts saved before 1.1.1.
    public var serial: Int?

    public init(page: Int, index: Int, folderID: String? = nil, serial: Int? = nil) {
        self.page = page
        self.index = index
        self.folderID = folderID
        self.serial = serial
    }
}

/// Which app is where: pages of items, plus the hidden apps.
///
/// A value type with no knowledge of the screen. After each change, `normalize` restores the rules: no page over
/// capacity, no empty pages or folders.
public struct Layout: Codable, Equatable, Sendable {
    public var pages: [[LayoutItem]]
    public var hidden: [String]
    public var slots: [String: Slot]

    public init(pages: [[LayoutItem]] = [], hidden: [String] = [], slots: [String: Slot] = [:]) {
        self.pages = pages
        self.hidden = hidden
        self.slots = slots
    }

    // MARK: Queries

    public var placedApps: [String] { pages.flatMap { $0.flatMap(\.appIDs) } }

    /// Where an item is. Apps inside folders aren't items of their own.
    public func position(ofItem id: String) -> (page: Int, index: Int)? {
        for (page, items) in pages.enumerated() {
            if let index = items.firstIndex(where: { $0.id == id }) { return (page, index) }
        }
        return nil
    }

    /// The folder with this ID.
    public func folder(_ id: String) -> Folder? {
        for case .folder(let folder) in pages.joined() where folder.id == id { return folder }
        return nil
    }

    // MARK: Building

    /// A fresh layout: apps by name, with Apple's utilities in one folder.
    public static func initial(for apps: [AppRecord], capacity: Int) -> Layout {
        let sorted = apps.sorted(by: Self.byName)
        let utilities = sorted.filter { $0.id.hasPrefix("/System/Applications/Utilities/") }
        let grouped = utilities.count > 1 ? Set(utilities.map(\.id)) : []
        var items = sorted.filter { !grouped.contains($0.id) }.map { LayoutItem.app($0.id) }
        if !grouped.isEmpty {
            items.append(.folder(Folder(name: "Utilities", apps: utilities.map(\.id))))
        }
        var layout = Layout(pages: [items])
        layout.normalize(capacity: capacity)
        return layout
    }

    /// Finder's order, with the path to settle ties.
    static func byName(_ a: AppRecord, _ b: AppRecord) -> Bool {
        let order = a.name.localizedStandardCompare(b.name)
        return order == .orderedSame ? a.id < b.id : order == .orderedAscending
    }

    /// Sorts everything by name into full pages. Folders are kept, and sorted inside too.
    public mutating func sortByName(_ names: [String: String], capacity: Int) {
        func name(_ item: LayoutItem) -> String {
            switch item {
            case .app(let id): names[id] ?? id
            case .folder(let folder): folder.name
            }
        }
        let items = pages.joined().map { item -> LayoutItem in
            guard case .folder(var folder) = item else { return item }
            folder.apps.sort { (names[$0] ?? $0).localizedStandardCompare(names[$1] ?? $1) == .orderedAscending }
            return .folder(folder)
        }
        pages = [items.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }]
        normalize(capacity: capacity)
    }

    // MARK: Upkeep

    /// Moves overflow to the next page and drops empty folders and pages.
    public mutating func normalize(capacity: Int, keepEmptyPages: Bool = false) {
        let capacity = max(1, capacity)
        for page in pages.indices {
            pages[page].removeAll { $0.isFolder && $0.appIDs.isEmpty }
        }
        if !keepEmptyPages { pages.removeAll(where: \.isEmpty) }
        var page = 0
        while page < pages.count {
            if pages[page].count > capacity {
                let spill = Array(pages[page][capacity...])
                pages[page].removeSubrange(capacity...)
                if page + 1 == pages.count { pages.append([]) }
                pages[page + 1].insert(contentsOf: spill, at: 0)
            }
            page += 1
        }
        if pages.isEmpty { pages = [[]] }
    }

    /// Matches the layout to what is installed. Missing apps keep a remembered slot, so an app
    /// that disappears briefly while it updates itself comes back to the same place.
    public mutating func reconcile(installed: [AppRecord], capacity: Int) {
        guard !installed.isEmpty else { return }
        let ids = Set(installed.map(\.id))
        for id in placedApps where !ids.contains(id) { remove(app: id) }

        let known = Set(placedApps).union(hidden)
        let missing = installed.filter { !known.contains($0.id) }
        let returning = missing.compactMap { app in slots[app.id].map { (app.id, $0) } }
            .sorted { a, b in
                let (x, y) = (a.1.serial ?? -1, b.1.serial ?? -1)
                return x != y ? x > y : (a.1.page, a.1.index) < (b.1.page, b.1.index)
            }
        for (id, slot) in returning { restore(app: id, to: slot) }
        for app in missing.sorted(by: Self.byName) where slots[app.id] == nil {
            append(.app(app.id), capacity: capacity)
        }
        for (id, _) in returning { slots[id] = nil }
        normalize(capacity: capacity)
    }

    /// Adds an item after everything else.
    private mutating func append(_ item: LayoutItem, capacity: Int) {
        if let last = pages.indices.last, pages[last].count < capacity {
            pages[last].append(item)
        } else {
            pages.append([item])
        }
    }

    /// Takes an app out of the grid or its folder, remembering where it was.
    mutating func remove(app id: String) {
        let serial = (slots.values.compactMap(\.serial).max() ?? 0) + 1
        for page in pages.indices {
            for index in pages[page].indices {
                switch pages[page][index] {
                case .app(id):
                    slots[id] = Slot(page: page, index: index, serial: serial)
                    pages[page].remove(at: index)
                    return
                case .folder(var folder):
                    guard let inner = folder.apps.firstIndex(of: id) else { continue }
                    slots[id] = Slot(page: page, index: inner, folderID: folder.id, serial: serial)
                    folder.apps.remove(at: inner)
                    pages[page][index] = .folder(folder)
                    return
                default:
                    continue
                }
            }
        }
    }

    /// Puts an app back in its slot, or as near as the pages now allow.
    mutating func restore(app id: String, to slot: Slot) {
        if let folderID = slot.folderID, var folder = folder(folderID),
           let at = position(ofItem: "folder:" + folderID) {
            folder.apps.insert(id, at: min(max(0, slot.index), folder.apps.count))
            pages[at.page][at.index] = .folder(folder)
            return
        }
        if pages.isEmpty { pages = [[]] }
        let page = min(max(0, slot.page), pages.count - 1)
        // A slot past the last page goes to the end, not into the middle of an unrelated page.
        let index = slot.page >= pages.count ? pages[page].count : min(max(0, slot.index), pages[page].count)
        pages[page].insert(.app(id), at: index)
    }

    // MARK: Hiding

    /// Takes an app off the pages and remembers where it was.
    public mutating func hide(app id: String, capacity: Int) {
        guard !hidden.contains(id) else { return }
        remove(app: id)
        hidden.append(id)
        normalize(capacity: capacity)
    }

    /// Puts a hidden app back.
    public mutating func unhide(app id: String, capacity: Int) {
        guard let index = hidden.firstIndex(of: id) else { return }
        hidden.remove(at: index)
        if let slot = slots.removeValue(forKey: id) {
            restore(app: id, to: slot)
        } else {
            append(.app(id), capacity: capacity)
        }
        normalize(capacity: capacity)
    }

    // MARK: Moving

    /// Removes an item for dragging. Empty pages stay until the drop so page numbers hold still.
    public func lifting(itemID: String) -> (layout: Layout, item: LayoutItem)? {
        guard let at = position(ofItem: itemID) else { return nil }
        var copy = self
        let item = copy.pages[at.page].remove(at: at.index)
        return (copy, item)
    }

    /// Takes an app out of a folder for dragging. A folder left with one app becomes that app.
    public func lifting(app id: String, fromFolder folderID: String) -> (layout: Layout, item: LayoutItem)? {
        guard let at = position(ofItem: "folder:" + folderID), var folder = folder(folderID),
              let index = folder.apps.firstIndex(of: id) else { return nil }
        folder.apps.remove(at: index)
        var copy = self
        switch folder.apps.count {
        case 0: copy.pages[at.page].remove(at: at.index)
        case 1: copy.pages[at.page][at.index] = .app(folder.apps[0])
        default: copy.pages[at.page][at.index] = .folder(folder)
        }
        return (copy, .app(id))
    }

    /// Inserts an item. A page one past the end is created.
    public func inserting(_ item: LayoutItem, page: Int, index: Int, capacity: Int) -> Layout {
        var copy = self
        let page = max(0, page)
        while copy.pages.count <= page { copy.pages.append([]) }
        // On a full page the item takes the last slot and pushes the old one along.
        let limit = min(copy.pages[page].count, max(1, capacity) - 1)
        copy.pages[page].insert(item, at: min(max(0, index), limit))
        copy.normalize(capacity: capacity, keepEmptyPages: true)
        return copy
    }

    /// Drops an app on another app or on a folder.
    public func combining(app id: String, onto targetID: String, folderName: String, newID: String = UUID().uuidString) -> Layout? {
        guard let at = position(ofItem: targetID) else { return nil }
        var copy = self
        switch copy.pages[at.page][at.index] {
        case .app(let other):
            guard other != id else { return nil }
            copy.pages[at.page][at.index] = .folder(Folder(id: newID, name: folderName, apps: [other, id]))
        case .folder(var folder):
            guard !folder.apps.contains(id) else { return nil }
            folder.apps.append(id)
            copy.pages[at.page][at.index] = .folder(folder)
        }
        return copy
    }

    /// Changes a folder in place. Its ID can't change.
    public mutating func update(folder id: String, _ change: (inout Folder) -> Void) {
        guard let at = position(ofItem: "folder:" + id), var folder = folder(id) else { return }
        change(&folder)
        folder.id = id
        pages[at.page][at.index] = .folder(folder)
    }

    /// Puts a folder's apps back on the page in its place.
    public mutating func ungroup(folder id: String, capacity: Int) {
        guard let at = position(ofItem: "folder:" + id), let folder = folder(id) else { return }
        pages[at.page].replaceSubrange(at.index...at.index, with: folder.apps.map { .app($0) })
        normalize(capacity: capacity)
    }

    /// Repairs a layout from an untrusted file: no app or folder may appear twice.
    public mutating func sanitize() {
        var seen = Set<String>(), folders = Set<String>()
        var uniqueHidden: [String] = []
        for id in hidden where seen.insert(id).inserted { uniqueHidden.append(id) }
        hidden = uniqueHidden
        pages = pages.map { page in
            page.compactMap { item in
                switch item {
                case .app(let id):
                    return seen.insert(id).inserted ? item : nil
                case .folder(var folder):
                    folder.apps = folder.apps.filter { seen.insert($0).inserted }
                    if !folders.insert(folder.id).inserted {
                        folder.id = UUID().uuidString
                        folders.insert(folder.id)
                    }
                    return folder.apps.isEmpty ? nil : .folder(folder)
                }
            }
        }
    }
}
