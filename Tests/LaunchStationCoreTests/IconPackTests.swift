import Foundation
import Testing
@testable import LaunchStationCore

@Suite struct IconPackTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "pack-\(UUID().uuidString)")
    private let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\"><circle cx=\"50\" cy=\"50\" r=\"30\"/></svg>"

    /// Writes a pack with one icon and tries to load it.
    private func load(_ icon: String, id: String = "com.example.test", files: [String: String] = [:], prepare: (URL) throws -> Void = { _ in }) throws -> IconPack {
        try load(json: "{\"format\":1,\"id\":\"\(id)\",\"name\":\"Test\",\"icons\":[\(icon)]}", files: files, prepare: prepare)
    }
    private func load(json: String, files: [String: String] = [:], prepare: (URL) throws -> Void = { _ in }) throws -> IconPack {
        let folder = root.appending(path: "a.iconpack")
        try? FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try json.write(to: folder.appending(path: "pack.json"), atomically: true, encoding: .utf8)
        for (name, text) in files { try text.write(to: folder.appending(path: name), atomically: true, encoding: .utf8) }
        try prepare(folder)
        return try IconPack.load(from: folder, glyphs: ["rocket"])
    }

    @Test func readsAMinimalPackAndFillsInDefaults() throws {
        let pack = try load(#"{"apps":["a.b"],"glyph":"rocket"}"#)
        #expect(pack.style == .flat && pack.others == .restyle && pack.author == "")
        #expect(pack.icons[0].color == "#FFFFFF" && pack.icons[0].material == .gloss)
        #expect(try load(#"{"names":["Foo"],"glyph":"mine.svg"}"#, files: ["mine.svg": svg]).icons[0].files == ["mine.svg"])
    }

    @Test func refusesPathsThatLeaveThePack() throws {
        for path in ["../secret.png", "/etc/x.png", "a/../../b.png", "./x.png", "a//b.png", "", "pack.json.txt", "run.sh"] {
            #expect(throws: IconPack.PackError.self, "\(path)") { try load(#"{"apps":["a"],"image":"\#(path)"}"#) }
        }
        #expect(throws: IconPack.PackError.self) {
            try load(#"{"apps":["a"],"image":"x.png"}"#) { try FileManager.default.createSymbolicLink(atPath: $0.appending(path: "x.png").path, withDestinationPath: "/etc/hosts") }
        }
        #expect(throws: IconPack.PackError.self) {
            try load(#"{"apps":["a"],"image":"d/x.png"}"#) { folder in
                let outside = root.appending(path: "outside")
                try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
                try Data([1]).write(to: outside.appending(path: "x.png"))
                try FileManager.default.createSymbolicLink(at: folder.appending(path: "d"), withDestinationURL: outside)
            }
        }
    }

    @Test func refusesUnsafeOrBrokenContents() throws {
        for id in ["", "..", "a/b", ".hidden", "a..b", String(repeating: "a", count: 101)] {
            #expect(throws: IconPack.PackError.self, "\(id)") { try load(#"{"apps":["a"],"glyph":"rocket"}"#, id: id) }
        }
        for icon in [#"{"glyph":"rocket"}"#, #"{"apps":["*"],"glyph":"rocket"}"#, #"{"apps":["a"]}"#, #"{"apps":["a"],"glyph":"nope"}"#,
                     #"{"apps":["a"],"glyph":"rocket","image":"x.png"}"#, #"{"apps":["a"],"glyph":"rocket","color":"red"}"#,
                     #"{"apps":["a"],"glyph":"rocket","background":[]}"#, #"{"apps":["a"],"glyph":"rocket","material":"cheese"}"#] {
            #expect(throws: IconPack.PackError.self, "\(icon)") { try load(icon) }
        }
        for bad in ["<script>1</script>", "<image href=\"http://a.b/c.png\"/>", "<!ENTITY x SYSTEM \"file:///etc/hosts\">"] {
            #expect(throws: IconPack.PackError.self, "\(bad)") { try load(#"{"apps":["a"],"glyph":"x.svg"}"#, files: ["x.svg": "<svg>\(bad)</svg>"]) }
        }
        #expect(throws: IconPack.PackError.tooNew) { try load(json: #"{"format":99}"#) }
        #expect(throws: IconPack.PackError.self) { try load(json: "nonsense") }
    }

    @Test func matchesTheMostSpecificIcon() {
        let pack = IconPack(id: "x", name: "X", icons: [
            .init(apps: ["com.maker.*"], glyph: "wild"), .init(apps: ["com.maker.tool*"], glyph: "wilder"),
            .init(apps: ["com.maker.tool2"], glyph: "exact"), .init(names: ["Loose App"], glyph: "named"),
        ])
        func glyph(_ id: String?, _ name: String = "n", file: String? = nil) -> String? {
            pack.icon(for: AppRecord(id: "p", name: name, bundleID: id, fileName: file))?.glyph
        }
        #expect(glyph("com.maker.x") == "wild")
        #expect(glyph("com.maker.tool3") == "wilder")
        #expect(glyph("COM.Maker.Tool2") == "exact")
        #expect(glyph(nil, "loose app") == "named")
        #expect(glyph("zz", "Lokal", file: "Loose App") == "named")
        #expect(glyph("com.makers") == nil)
    }

    @Test func themesChooseTheirPacks() {
        var theme = IconTheme()
        #expect(theme.packID == nil)
        theme.look = .linen
        #expect(theme.packID == "com.launchstation.skeuomorphic")
        theme.pack = IconTheme.appIcons
        #expect(theme.packID == nil)
        theme.pack = "com.example.mine"
        #expect(theme.packID == "com.example.mine")
    }

    @Test func colors() {
        #expect(PackColor(hex: "#fff") == .white)
        #expect(PackColor(hex: "#1A2B3C")?.hex == "#1A2B3C")
        for bad in ["", "fff", "#ffff", "#GG0000", "#+1+1+1"] { #expect(PackColor(hex: bad) == nil) }
    }
}
