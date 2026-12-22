import AppKit
import LaunchStationCore
import Testing
@testable import LaunchStation

/// Installing, choosing and drawing icon packs.
@MainActor @Suite(.serialized) struct PackTests {
    private let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/IconPacks").standardizedFileURL
    private let root = FileManager.default.temporaryDirectory.appending(path: "LaunchStationPacks-" + UUID().uuidString)
    private let light = IconLook(kind: .color, dark: false)

    private func library() -> PackLibrary { PackLibrary(resources: resources, directory: root.appending(path: "data")) }
    private func app(_ id: String, _ name: String = "x") -> AppRecord { AppRecord(id: "/\(id).app", name: name, bundleID: id) }

    /// Writes a pack with one icon.
    private func pack(_ id: String = "com.example.p", glyph: String = "mine.svg", extra: String? = nil) throws -> URL {
        let url = root.appending(path: "source/P.iconpack")
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try "{\"format\":1,\"id\":\"\(id)\",\"name\":\"P\",\"icons\":[{\"apps\":[\"a.b\"],\"glyph\":\"\(glyph)\",\"background\":[\"#FF0000\"]}]}"
            .write(to: url.appending(path: "pack.json"), atomically: true, encoding: .utf8)
        try "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\"><rect x=\"25\" y=\"25\" width=\"50\" height=\"50\" fill=\"currentColor\"/></svg>"
            .write(to: url.appending(path: "mine.svg"), atomically: true, encoding: .utf8)
        if let extra { try "x".write(to: url.appending(path: extra), atomically: true, encoding: .utf8) }
        return url
    }

    /// Red, green, blue and opacity, from the top left, as fractions of the size.
    private func color(_ image: CGImage, _ x: Double, _ y: Double) -> [Double] {
        let data = image.dataProvider!.data! as Data
        let start = Int(Double(image.height) * y) * image.bytesPerRow + Int(Double(image.width) * x) * 4
        return (0..<4).map { Double(data[start + $0]) / 255 }
    }

    @Test func theAppComesWithGlyphsButNoPacks() throws {
        let library = library(), glyphs = try FileManager.default.contentsOfDirectory(atPath: resources.appending(path: "Glyphs").path)
        #expect(library.packs.isEmpty && glyphs.count > 50)
        // Every glyph has to draw, since pack makers rely on them.
        for file in glyphs {
            let art = PackArt(source: .recipe(resources.appending(path: "Glyphs/\(file)"), IconPack.Icon()), style: .flat, revision: 0)
            let image = try #require(PackRenderer.render(art, look: light, pixels: 64) { _ in nil }, "\(file)")
            #expect(image.width == 64)
        }
    }

    @Test func theExampleInTheGuideDrawsInEveryStyle() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = library()
        try library.install(resources.appending(path: "../../docs/Example.iconpack").standardizedFileURL)
        let installed = try #require(library.packs.first)
        #expect(Set(installed.pack.icons.map(\.material)).count >= 6)
        for look in [light, IconLook(kind: .color, dark: true), IconLook(kind: .clear, dark: true), IconLook(kind: .tinted(hue: 0.6, saturation: 0.8, brightness: 0.9), dark: false)] {
            for art in library.allArt(in: installed) { #expect(PackRenderer.render(art, look: look, pixels: 32) { _ in nil } != nil) }
        }
    }

    @Test func aPackThatNoLongerComesWithTheAppIsForgotten() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (saved, expected) in [("com.launchstation.flat", IconTheme.matchTheme), ("com.example.gone", "com.example.gone"), (IconTheme.appIcons, IconTheme.appIcons)] {
            try "{\"theme\":{\"pack\":\"\(saved)\"}}".write(to: root.appending(path: "preferences.json"), atomically: true, encoding: .utf8)
            #expect(Store(directory: root, resources: resources).preferences.theme.pack == expected)
        }
    }

    /// Resources with a pack for each theme that can have one.
    private func themedResources() throws -> URL {
        let url = root.appending(path: "resources")
        for (id, style) in [("com.launchstation.flat", "flat"), ("com.launchstation.skeuomorphic", "skeuomorphic")] {
            let folder = url.appending(path: "\(style).iconpack")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try "{\"format\":1,\"id\":\"\(id)\",\"name\":\"\(style)\",\"style\":\"\(style)\",\"icons\":[{\"apps\":[\"com.apple.Safari\"],\"glyph\":\"compass\"}]}"
                .write(to: folder.appending(path: "pack.json"), atomically: true, encoding: .utf8)
        }
        try FileManager.default.copyItem(at: resources.appending(path: "Glyphs"), to: url.appending(path: "Glyphs"))
        return url
    }

    @Test func installsOnlyTheFilesAPackMentions() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = library(), before = library.revision
        try library.install(pack(extra: "stray.command"))
        let installed = try #require(library.pack("com.example.p"))
        #expect(!installed.isBuiltIn && library.revision > before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: installed.folder.path).sorted() == ["mine.svg", "pack.json"])
        // Again, to replace it, and nothing is left behind.
        try library.install(pack())
        #expect(library.packs.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: installed.folder.deletingLastPathComponent().path) == ["com.example.p.iconpack"])
        #expect(self.library().pack("com.example.p") != nil)
    }

    @Test func aBadPackLeavesTheInstalledOneAlone() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = PackLibrary(resources: try themedResources(), directory: root.appending(path: "data"))
        try library.install(pack())
        #expect(throws: IconPack.PackError.self) { try library.install(pack(glyph: "missing.svg")) }
        #expect(throws: IconPack.PackError.self) { try library.install(pack("com.launchstation.flat")) }
        #expect(library.pack("com.example.p")?.pack.icons[0].glyph == "mine.svg")
    }

    @Test func drawsColorsAndLeavesTheCornersClear() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = library()
        try library.install(pack())
        let art = try #require(library.art(for: app("a.b"), pack: "com.example.p"))
        let image = try #require(PackRenderer.render(art, look: light, pixels: 128) { _ in nil })
        #expect(color(image, 0.5, 0.5).allSatisfy { $0 > 0.98 })
        let edge = color(image, 0.18, 0.5)
        #expect(edge[0] > 0.98 && edge[1] < 0.02 && edge[2] < 0.02)
        #expect(color(image, 0.02, 0.02)[3] < 0.02)
        let dark = try #require(PackRenderer.render(art, look: IconLook(kind: .color, dark: true), pixels: 128) { _ in nil })
        #expect(color(dark, 0.5, 0.5)[0] > 0.9 && color(dark, 0.18, 0.5)[0] < 0.25)
    }

    @Test func uncoveredAppsAreRestyledAndAMissingPackChangesNothing() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let library = PackLibrary(resources: try themedResources(), directory: root)
        #expect(library.art(for: app("no.such.app"), pack: "com.launchstation.flat")?.source == .restyle)
        #expect(library.art(for: app("com.apple.Safari"), pack: "com.example.gone") == nil)
        #expect(library.art(for: app("com.apple.Safari"), pack: nil) == nil)
    }

    @Test func theStarterPackInstalls() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let library = library(), url = root.appending(path: "Ünï côde!.iconpack")
        try library.writeStarter(to: url, apps: [app("com.apple.Safari", "Safari")])
        try library.install(url)
        #expect(library.packs.count == 1)
        #expect(try String(contentsOf: url.appending(path: "Apps and Glyphs.txt"), encoding: .utf8).contains("Safari\tcom.apple.Safari"))
    }

    /// macOS empties the cache when memory is short. An icon drawn just then must still be shown.
    @Test func iconsSurviveTheCacheBeingEmptied() async throws {
        let provider = IconProvider.shared
        let emptying = Task.detached { while !Task.isCancelled { provider.emptyCache() } }
        defer { emptying.cancel() }
        let art = PackArt(source: .recipe(resources.appending(path: "Glyphs/envelope.svg"), IconPack.Icon()), style: .flat, revision: 0)
        var missing = 0
        for stamp in 0..<150 {
            let request = IconRequest(path: "/x", stamp: Double(stamp), look: light, pixels: 32, art: art)
            if await provider.image(request) == nil { missing += 1 }
        }
        #expect(missing == 0)
    }

    @Test func aThemeBringsItsPackIfThereIsOne() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(directory: root, resources: try themedResources())
        store.update(installed: [app("com.apple.Safari", "Safari")])
        func art() -> PackArt? { store.iconRequest("/com.apple.Safari.app", size: 64, scale: 2).art }
        #expect(art() == nil)
        store.preferences.theme.look = .linen
        #expect(art()?.style == .skeuomorphic)
        store.preferences.theme.look = .sequoia
        #expect(art()?.style == .flat)
        store.preferences.theme.pack = IconTheme.appIcons
        #expect(art() == nil)
    }
}
