import Foundation
import LaunchStationCore

/// Finds installed apps by walking the folders macOS keeps them in.
enum AppScanner {
    /// Folders to search. Safari really lives in a cryptex, a separately updated part of the system.
    static var roots: [String] {
        var roots = ["/System/Applications", "/System/Cryptexes/App/System/Applications"]
        if !Options.current.systemAppsOnly {
            roots = ["/Applications", NSHomeDirectory() + "/Applications"] + roots
        }
        return roots
    }

    /// Reads every root from disk. Slow enough to belong off the main thread.
    static func scan() -> [AppRecord] {
        var found: [AppRecord] = [], paths = Set<String>()
        for root in roots { walk(URL(fileURLWithPath: root, isDirectory: true), depth: 0, into: &found, seen: &paths) }

        // The same app can be reachable twice, such as Safari through its cryptex.
        var kept = Set<String>()
        let unique = found.filter { app in
            guard let bundleID = app.bundleID else { return true }
            if bundleID == Bundle.main.bundleIdentifier { return false }
            return kept.insert(bundleID + "\n" + app.name).inserted
        }

        // Tell same-named apps apart by file name: macOS has both "Siri" and "Siri AI", each displayed as Siri.
        let counts = Dictionary(grouping: unique, by: \.name).mapValues(\.count)
        return unique.map { app in
            guard counts[app.name, default: 0] > 1 else { return app }
            var app = app
            app.name = app.fileName
            return app
        }
    }

    /// Collects apps in a folder and up to three levels below it, without following links or looking inside apps.
    private static func walk(_ directory: URL, depth: Int, into found: inout [AppRecord], seen: inout Set<String>) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { return }
        for entry in entries.sorted(by: { $0.path < $1.path }) {
            let values = try? entry.resourceValues(forKeys: Set(keys))
            if entry.pathExtension.lowercased() == "app" {
                guard values?.isHidden != true, seen.insert(entry.resolvingSymlinksInPath().path).inserted,
                      let app = record(for: entry) else { continue }
                found.append(app)
            } else if values?.isDirectory == true, values?.isSymbolicLink != true, depth < 3 {
                walk(entry, depth: depth + 1, into: &found, seen: &seen)
            }
        }
    }

    /// Reads one app, or returns nil if the bundle is broken or still being copied.
    private static func record(for url: URL) -> AppRecord? {
        let plist = url.appendingPathComponent("Contents/Info.plist")
        // Bundle caches its Info.plist for the life of the process, so read the file to notice updates.
        let info = NSDictionary(contentsOf: plist) as? [String: Any]
        // iOS apps on Apple silicon keep the real bundle in Wrapper.
        guard info != nil || FileManager.default.fileExists(atPath: url.appendingPathComponent("Wrapper").path) else { return nil }
        let fileName = url.deletingPathExtension().lastPathComponent
        var name = FileManager.default.displayName(atPath: url.path)
        if name.lowercased().hasSuffix(".app") { name = String(name.dropLast(4)) }
        let modified = (try? FileManager.default.attributesOfItem(atPath: info == nil ? url.path : plist.path))?[.modificationDate] as? Date
        return AppRecord(id: url.path, name: name, bundleID: info?["CFBundleIdentifier"] as? String,
                         fileName: fileName, stamp: modified?.timeIntervalSince1970 ?? 0)
    }
}

/// Calls back shortly after anything changes in the app folders.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: () -> Void

    init(paths: [String], onChange: @escaping () -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            Unmanaged<FolderWatcher>.fromOpaque(info!).takeUnretainedValue().onChange()
        }
        // The delay lets installers finish before the rescan.
        stream = FSEventStreamCreate(nil, callback, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2,
                                     FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
