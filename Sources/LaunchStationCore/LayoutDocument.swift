import Foundation

/// The file written by Export Layout.
public struct LayoutDocument: Codable, Sendable {
    public static let formatID = "launchstation.layout"

    /// Enough about an app to find it on another Mac.
    public struct AppInfo: Codable, Sendable {
        public var name: String
        public var bundleID: String?
    }

    /// Why a file can't be imported.
    public enum ImportError: LocalizedError, Equatable {
        case notALayout, newerVersion

        public var errorDescription: String? {
            switch self {
            case .notALayout: "This file isn’t a LaunchStation layout."
            case .newerVersion: "This layout was made by a newer version of LaunchStation."
            }
        }
    }

    public var format = Self.formatID
    public var version = 1
    public var layout: Layout
    public var apps: [String: AppInfo]
    public var grid: GridSize
    public var theme: IconTheme

    public init(layout: Layout, installed: [AppRecord], grid: GridSize, theme: IconTheme) {
        self.layout = layout
        self.grid = grid
        self.theme = theme
        let used = Set(layout.placedApps).union(layout.hidden).union(layout.slots.keys)
        apps = Dictionary(uniqueKeysWithValues: installed.filter { used.contains($0.id) }
            .map { ($0.id, AppInfo(name: $0.name, bundleID: $0.bundleID)) })
    }

    /// The file's contents, as readable JSON.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Reads a file, checking its format and version before the rest.
    public static func decode(_ data: Data) throws -> LayoutDocument {
        struct Header: Decodable { var format: String; var version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == formatID else {
            throw ImportError.notALayout
        }
        guard header.version <= 1 else { throw ImportError.newerVersion }
        guard let document = try? JSONDecoder().decode(LayoutDocument.self, from: data) else {
            throw ImportError.notALayout
        }
        return document
    }

    /// Fits the layout to this Mac. An app at a different path is found by its bundle ID.
    public func resolved(installed: [AppRecord]) -> (layout: Layout, missing: [String]) {
        let paths = Set(installed.map(\.id))
        var byBundle: [String: [String]] = [:]
        for app in installed { if let bundle = app.bundleID { byBundle[bundle, default: []].append(app.id) } }
        var used = Set(apps.keys).intersection(paths)
        var map: [String: String] = [:]
        for (id, info) in apps.sorted(by: { $0.key < $1.key }) where !paths.contains(id) {
            if let bundle = info.bundleID, let match = byBundle[bundle]?.first(where: { !used.contains($0) }) {
                map[id] = match
                used.insert(match)
            }
        }
        func resolve(_ id: String) -> String { map[id] ?? id }

        var result = layout
        result.pages = layout.pages.map { $0.map { item in
            switch item {
            case .app(let id): return .app(resolve(id))
            case .folder(var folder):
                folder.apps = folder.apps.map(resolve)
                return .folder(folder)
            }
        } }
        result.hidden = layout.hidden.map(resolve)
        result.slots = Dictionary(layout.slots.map { (resolve($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
        result.sanitize()
        let missing = result.placedApps.filter { !paths.contains($0) }
            .map { apps[$0]?.name ?? (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
        result.reconcile(installed: installed, capacity: grid.capacity)
        return (result, missing)
    }
}
