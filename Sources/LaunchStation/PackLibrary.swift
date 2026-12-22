import AppKit
import LaunchStationCore

/// The icon packs that can be used: the ones that come with the app, and the ones the user added.
@MainActor @Observable final class PackLibrary {
    /// A pack and where its files are.
    struct Installed: Identifiable {
        var pack: IconPack
        var folder: URL
        var isBuiltIn: Bool
        var id: String { pack.id }
    }

    private(set) var packs: [Installed] = []
    /// Goes up on every reload, so icons from an older copy of a pack aren't reused.
    private(set) var revision = 0
    @ObservationIgnored private let builtIn: URL
    @ObservationIgnored private let user: URL
    /// Finding an app's icon means searching the pack, so each answer is kept.
    @ObservationIgnored private var found: [String: PackArt?] = [:]
    @ObservationIgnored private var glyphs: Set<String> = []

    /// `resources` holds the built-in packs and glyphs. `directory` is the app's data folder.
    init(resources: URL? = nil, directory: URL) {
        builtIn = resources ?? Bundle.main.resourceURL!.appending(path: "IconPacks")
        user = directory.appending(path: "Icon Packs", directoryHint: .isDirectory)
        reload()
    }

    /// Reads every pack again. One that can't be read is left out.
    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: builtIn.appending(path: "Glyphs").path)) ?? []
        glyphs = Set(files.filter { $0.hasSuffix(".svg") }.map { String($0.dropLast(4)) })
        packs = read(builtIn, isBuiltIn: true) + read(user, isBuiltIn: false)
        found = [:]
        revision += 1
    }

    private func read(_ folder: URL, isBuiltIn: Bool) -> [Installed] {
        let entries = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return entries.filter { $0.pathExtension == IconPack.fileExtension }.compactMap { url in
            do { return Installed(pack: try IconPack.load(from: url, glyphs: glyphs), folder: url, isBuiltIn: isBuiltIn) } catch {
                NSLog("LaunchStation: skipped icon pack %@: %@", url.lastPathComponent, error.localizedDescription)
                return nil
            }
        }
        .sorted { $0.pack.name.localizedStandardCompare($1.pack.name) == .orderedAscending }
    }

    func pack(_ id: String?) -> Installed? { id.flatMap { id in packs.first { $0.id == id } } }

    /// How to draw an app with a pack, or nil to use the app's own icon.
    func art(for app: AppRecord, pack id: String?) -> PackArt? {
        guard let installed = pack(id) else { return nil }
        let key = "\(installed.id)|\(app.id)"
        if let known = found[key] { return known }
        let art = makeArt(for: app, installed)
        found[key] = .some(art)
        return art
    }

    private func makeArt(for app: AppRecord, _ installed: Installed) -> PackArt? {
        let pack = installed.pack
        guard let icon = pack.icon(for: app) else {
            return pack.others == .restyle ? PackArt(source: .restyle, style: pack.style, revision: revision) : nil
        }
        return PackArt(source: source(icon, in: installed.folder), style: pack.style, revision: revision)
    }

    private func source(_ icon: IconPack.Icon, in folder: URL) -> PackArt.Source {
        if let image = icon.image { return .image(folder.appending(path: image), dark: icon.darkImage.map { folder.appending(path: $0) }) }
        let glyph = icon.glyph ?? ""
        let file = glyph.contains(".") ? folder.appending(path: glyph) : builtIn.appending(path: "Glyphs/\(glyph).svg")
        return .recipe(file, icon)
    }

    /// Every icon in a pack, for previews.
    func allArt(in installed: Installed) -> [PackArt] {
        installed.pack.icons.map { PackArt(source: source($0, in: installed.folder), style: installed.pack.style, revision: revision) }
    }

    // MARK: Changing

    /// Checks a pack without installing it.
    func inspect(_ url: URL) throws -> IconPack {
        let pack = try IconPack.load(from: url, glyphs: glyphs)
        if packs.contains(where: { $0.isBuiltIn && $0.id.lowercased() == pack.id.lowercased() }) {
            throw IconPack.PackError.invalid("Its id belongs to a pack that comes with LaunchStation.")
        }
        return pack
    }

    /// Copies a pack into the data folder, replacing one with the same ID. Only the files it mentions are copied.
    @discardableResult func install(_ url: URL) throws -> IconPack {
        let pack = try inspect(url), files = FileManager.default
        try files.createDirectory(at: user, withIntermediateDirectories: true)
        let copy = user.appending(path: ".\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: copy) }
        try files.createDirectory(at: copy, withIntermediateDirectories: true)
        for name in Set(["pack.json"] + pack.icons.flatMap(\.files)) {
            let target = copy.appending(path: name)
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: url.appending(path: name), to: target)
        }
        // Checked again, in case the source changed while it was being copied.
        _ = try IconPack.load(from: copy, glyphs: glyphs)
        let place = user.appending(path: "\(pack.id).\(IconPack.fileExtension)", directoryHint: .isDirectory)
        if files.fileExists(atPath: place.path) { _ = try files.replaceItemAt(place, withItemAt: copy) } else { try files.moveItem(at: copy, to: place) }
        reload()
        return pack
    }

    /// Moves a pack the user added to the Trash.
    func remove(_ id: String) throws {
        guard let installed = pack(id), !installed.isBuiltIn else { return }
        try FileManager.default.trashItem(at: installed.folder, resultingItemURL: nil)
        reload()
    }

    /// Writes a small working pack to build on, with a list of the installed apps and their identifiers.
    func writeStarter(to url: URL, apps: [AppRecord]) throws {
        let files = FileManager.default
        try files.createDirectory(at: url, withIntermediateDirectories: false)
        let name = url.deletingPathExtension().lastPathComponent
        let slug = name.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        let pack = IconPack(id: "com.example." + String(slug.prefix(60)), name: String(name.prefix(100)), author: "Your name", about: "A starting point.", icons: [
            .init(apps: ["com.apple.Notes"], glyph: "star.svg", background: ["#FFD60A", "#FF9F0A"], color: "#FFFFFF"),
            .init(apps: ["com.apple.Safari"], glyph: "compass", background: ["#64D2FF", "#0A84FF"]),
        ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(pack).write(to: url.appending(path: "pack.json"))
        let star = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\">\n  <path fill=\"currentColor\" d=\"M50 18l9.7 20.6 22.6 2.8-16.7 15.4 4.4 22.4L50 68.1 30 79.2l4.4-22.4L17.7 41.4l22.6-2.8z\"/>\n</svg>\n"
        try star.write(to: url.appending(path: "star.svg"), atomically: true, encoding: .utf8)
        let list = apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map { "\($0.name)\t\($0.bundleID ?? "no identifier, use its name")" }
        try ("Apps on this Mac, and what to put under \"apps\" in pack.json:\n\n" + list.joined(separator: "\n") + "\n\nBuilt-in glyphs:\n\n" + glyphs.sorted().joined(separator: ", ") + "\n")
            .write(to: url.appending(path: "Apps and Glyphs.txt"), atomically: true, encoding: .utf8)
    }
}
