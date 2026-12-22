import Foundation

/// A set of icons that replaces the ones apps come with. docs/ICON-PACKS.md describes the format for authors.
///
/// On disk a pack is a folder named `Something.iconpack` with a `pack.json` and the files it mentions. Packs come
/// from strangers, so nothing in one is trusted: `load` checks every name, path and size before anything is drawn.
public struct IconPack: Codable, Hashable, Identifiable, Sendable {
    /// The newest format this version can read.
    public static let currentFormat = 1
    public static let fileExtension = "iconpack"

    /// How recipes are drawn, and how apps the pack doesn't cover are made to fit in.
    public enum Style: String, Codable, CaseIterable, Sendable { case flat, skeuomorphic }
    /// What happens to apps the pack doesn't cover.
    public enum Others: String, Codable, CaseIterable, Sendable {
        /// Their own icon, in the pack's shape and finish.
        case restyle
        /// Their own icon, untouched.
        case original
    }
    /// What a skeuomorphic icon is made of.
    public enum Material: String, Codable, CaseIterable, Sendable { case gloss, glass, metal, paper, leather, wood, linen }

    /// One icon and the apps that use it: either a finished image, or a recipe of a glyph on a background.
    public struct Icon: Codable, Hashable, Sendable {
        /// Bundle identifiers. A `*` at the end matches anything that starts the same way.
        public var apps: [String]
        /// App names, for apps whose identifier varies.
        public var names: [String]
        /// An image file, drawn as it is.
        public var image: String?
        /// The image for the dark icon style.
        public var darkImage: String?
        /// An SVG file in the pack, or the name of a glyph that comes with LaunchStation.
        public var glyph: String?
        /// One color, or a gradient from top to bottom.
        public var background: [String]
        /// Replaces `currentColor` in the glyph.
        public var color: String
        public var material: Material

        public init(apps: [String] = [], names: [String] = [], image: String? = nil, darkImage: String? = nil, glyph: String? = nil,
                    background: [String] = ["#8E8E93"], color: String = "#FFFFFF", material: Material = .gloss) {
            self.apps = apps
            self.names = names
            self.image = image
            self.darkImage = darkImage
            self.glyph = glyph
            self.background = background
            self.color = color
            self.material = material
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(apps: try c.decodeIfPresent([String].self, forKey: .apps) ?? [],
                      names: try c.decodeIfPresent([String].self, forKey: .names) ?? [],
                      image: try c.decodeIfPresent(String.self, forKey: .image),
                      darkImage: try c.decodeIfPresent(String.self, forKey: .darkImage),
                      glyph: try c.decodeIfPresent(String.self, forKey: .glyph),
                      background: try c.decodeIfPresent([String].self, forKey: .background) ?? ["#8E8E93"],
                      color: try c.decodeIfPresent(String.self, forKey: .color) ?? "#FFFFFF",
                      material: try c.decodeIfPresent(Material.self, forKey: .material) ?? .gloss)
        }

        /// The files this icon needs from the pack's folder.
        public var files: [String] { [image, darkImage, glyph.flatMap { IconPack.isFile($0) ? $0 : nil }].compactMap { $0 } }
    }

    public var format: Int
    /// Unique to the pack, such as `com.example.pastel`. Installing a pack replaces one with the same ID.
    public var id: String
    public var name: String
    public var author: String
    public var about: String
    public var style: Style
    public var others: Others
    public var icons: [Icon]

    public init(id: String, name: String, author: String = "", about: String = "", style: Style = .flat, others: Others = .restyle, icons: [Icon] = []) {
        format = Self.currentFormat
        self.id = id
        self.name = name
        self.author = author
        self.about = about
        self.style = style
        self.others = others
        self.icons = icons
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(Int.self, forKey: .format)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        about = try c.decodeIfPresent(String.self, forKey: .about) ?? ""
        style = try c.decodeIfPresent(Style.self, forKey: .style) ?? .flat
        others = try c.decodeIfPresent(Others.self, forKey: .others) ?? .restyle
        icons = try c.decode([Icon].self, forKey: .icons)
    }

    // MARK: Reading

    /// Why a pack can't be used. The text is written for the person making it.
    public enum PackError: LocalizedError, Equatable {
        case noManifest, tooNew, tooLarge
        case unreadable(String)
        case invalid(String)

        public var errorDescription: String? {
            switch self {
            case .noManifest: "This isn’t an icon pack. It has no pack.json."
            case .tooNew: "This icon pack was made for a newer version of LaunchStation."
            case .tooLarge: "This icon pack is too large."
            case .unreadable(let detail): "pack.json can’t be read. \(detail)"
            case .invalid(let detail): "This icon pack has a mistake in it. \(detail)"
            }
        }
    }

    static let maxIcons = 5000
    static let maxFile = 10 << 20
    static let maxTotal = 300 << 20
    static let imageTypes: Set = ["png", "jpg", "jpeg", "heic", "webp", "tiff", "icns", "svg"]

    /// Reads a pack and checks everything in it. `glyphs` are the names of the glyphs that come with LaunchStation.
    public static func load(from folder: URL, glyphs: Set<String>) throws -> IconPack {
        let manifest = folder.appending(path: "pack.json")
        guard FileManager.default.fileExists(atPath: manifest.path) else { throw PackError.noManifest }
        guard try size(of: "pack.json", in: folder) <= maxFile else { throw PackError.tooLarge }
        let data = try Data(contentsOf: manifest)
        struct Header: Decodable { var format: Int }
        if let header = try? JSONDecoder().decode(Header.self, from: data), header.format > currentFormat { throw PackError.tooNew }
        let pack: IconPack
        do { pack = try JSONDecoder().decode(IconPack.self, from: data) } catch { throw PackError.unreadable(explain(error)) }
        try pack.check(in: folder, glyphs: glyphs)
        return pack
    }

    /// Checks names, colors and files, and throws for the first problem.
    func check(in folder: URL, glyphs: Set<String>) throws {
        guard id.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9.\-]{0,99}/#) != nil, !id.contains("..") else {
            throw PackError.invalid("The id may only have letters, digits, dots and dashes.")
        }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 100, author.count <= 100, about.count <= 1000 else {
            throw PackError.invalid("The name is missing, or the name, author or description is too long.")
        }
        guard icons.count <= Self.maxIcons else { throw PackError.tooLarge }
        var total = 0, seen: Set<String> = []
        for (index, icon) in icons.enumerated() {
            let label = "Icon \(index + 1) (\(icon.apps.first ?? icon.names.first ?? "no app"))"
            guard !(icon.apps + icon.names).contains(where: { $0.isEmpty || $0 == "*" }), !(icon.apps + icon.names).isEmpty else {
                throw PackError.invalid("\(label) doesn’t say which app it is for.")
            }
            guard (icon.image == nil) != (icon.glyph == nil) else { throw PackError.invalid("\(label) needs either an image or a glyph.") }
            for color in icon.background + [icon.color] where PackColor(hex: color) == nil {
                throw PackError.invalid("\(label) has a color that isn’t like #1A2B3C: \(color)")
            }
            guard (1...4).contains(icon.background.count) else { throw PackError.invalid("\(label) needs one to four background colors.") }
            if let glyph = icon.glyph, !Self.isFile(glyph), !glyphs.contains(glyph) { throw PackError.invalid("\(label) uses an unknown glyph: \(glyph)") }
            if let glyph = icon.glyph, Self.isFile(glyph), !glyph.lowercased().hasSuffix(".svg") { throw PackError.invalid("\(label) has a glyph that isn’t an SVG file.") }
            for file in icon.files where seen.insert(file).inserted {
                let bytes = try Self.size(of: file, in: folder)
                total += bytes
                guard bytes <= Self.maxFile, total <= Self.maxTotal else { throw PackError.tooLarge }
                if file.lowercased().hasSuffix(".svg") { try Self.checkSVG(file, in: folder) }
            }
        }
    }

    /// Whether a glyph is a file in the pack rather than a built-in name.
    static func isFile(_ glyph: String) -> Bool { glyph.contains(".") || glyph.contains("/") }

    /// The size of a file, after making sure it is an ordinary file that is really inside the folder.
    private static func size(of file: String, in folder: URL) throws -> Int {
        let parts = file.split(separator: "/", omittingEmptySubsequences: false)
        guard !file.isEmpty, file.count < 300, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }), !file.contains("\\"), !file.contains("\0"),
              file == "pack.json" || imageTypes.contains((file as NSString).pathExtension.lowercased()) else {
            throw PackError.invalid("\(file) isn’t a file name a pack can use.")
        }
        // Checked at each level, so a link can't lead out of the pack.
        var url = folder
        for part in parts {
            url.append(path: String(part))
            guard let type = try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType else {
                throw PackError.invalid("\(file) is missing.")
            }
            guard type != .typeSymbolicLink else { throw PackError.invalid("\(file) is a link. Packs must contain the file itself.") }
        }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw PackError.invalid("\(file) isn’t a file.") }
        return values.fileSize ?? 0
    }

    /// Refuses SVG features that reach outside the drawing.
    private static func checkSVG(_ file: String, in folder: URL) throws {
        guard let text = try? String(contentsOf: folder.appending(path: file), encoding: .utf8), text.count <= 1 << 20 else {
            throw PackError.invalid("\(file) isn’t text, or is over 1 MB.")
        }
        let lower = text.lowercased()
        for word in ["<!entity", "<!doctype", "<script", "<image", "<foreignobject", "<style", "@import", "file:", "url(http", "href=\"http"] where lower.contains(word) {
            throw PackError.invalid("\(file) uses \(word), which packs can’t.")
        }
    }

    /// Where in the JSON decoding failed, in words.
    private static func explain(_ error: Error) -> String {
        func place(_ context: DecodingError.Context) -> String {
            let path = context.codingPath.map { $0.intValue.map { "item \($0 + 1)" } ?? $0.stringValue }.joined(separator: ", ")
            return path.isEmpty ? "" : " Look at: \(path)."
        }
        switch error as? DecodingError {
        case .keyNotFound(let key, let context): return "“\(key.stringValue)” is missing.\(place(context))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context): return "A value has the wrong type.\(place(context))"
        case .dataCorrupted(let context): return "\(context.codingPath.isEmpty ? "It isn’t valid JSON." : "A value isn’t one LaunchStation knows.")\(place(context))"
        default: return error.localizedDescription
        }
    }

    // MARK: Matching

    /// The icon for an app. A full identifier beats one with `*`, which beats a name.
    public func icon(for app: AppRecord) -> Icon? {
        if let id = app.bundleID?.lowercased() {
            if let exact = icons.first(where: { $0.apps.contains { $0.lowercased() == id } }) { return exact }
            var best: (length: Int, icon: Icon)?
            for icon in icons {
                for pattern in icon.apps where pattern.hasSuffix("*") {
                    let prefix = pattern.dropLast().lowercased()
                    if id.hasPrefix(prefix), prefix.count > best?.length ?? 0 { best = (prefix.count, icon) }
                }
            }
            if let best { return best.icon }
        }
        let names = [app.name.lowercased(), app.fileName.lowercased()]
        return icons.first { $0.names.contains { names.contains($0.lowercased()) } }
    }
}

/// A color written like `#1A2B3C` or `#FFF`.
public struct PackColor: Hashable, Sendable {
    public var red, green, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init?(hex: String) {
        guard hex.hasPrefix("#") else { return nil }
        var digits = String(hex.dropFirst())
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        self.init(red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }

    public var hex: String { String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded())) }
    /// How bright it looks, from 0 to 1.
    public var luminance: Double { 0.3 * red + 0.59 * green + 0.11 * blue }

    /// Part of the way to another color.
    public func mixed(with other: PackColor, _ amount: Double) -> PackColor {
        PackColor(red: red + (other.red - red) * amount, green: green + (other.green - green) * amount, blue: blue + (other.blue - blue) * amount)
    }
    public static let black = PackColor(red: 0, green: 0, blue: 0)
    public static let white = PackColor(red: 1, green: 1, blue: 1)
}
