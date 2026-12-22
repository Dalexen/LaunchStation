import AppKit
import LaunchStationCore

/// `--preview-pack`: checks a pack, then draws all of its icons into one picture.
@MainActor enum PackPreview {
    /// Returns the exit code.
    static func run(pack path: String, to output: URL, style: IconStyle) -> Int32 {
        let library = PackLibrary(directory: URL(fileURLWithPath: "/nonexistent"))
        do {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            let installed = try library.pack(path) ?? PackLibrary.Installed(pack: library.inspect(folder), folder: folder, isBuiltIn: false)
            var theme = IconTheme()
            theme.style = style
            theme.shade = .dark
            let look = IconLook(theme: theme, systemDark: false), size = 128, columns = 14
            let art = library.allArt(in: installed), rows = max(1, (art.count + columns - 1) / columns)
            guard let context = CGContext(data: nil, width: columns * size, height: rows * size, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 1 }
            context.setFillColor(CGColor(srgbRed: 0.33, green: 0.42, blue: 0.55, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
            var failed = 0
            for (index, art) in art.enumerated() {
                guard let image = PackRenderer.render(art, look: look, pixels: size, original: { _ in nil }) else {
                    failed += 1
                    print("Can’t draw icon \(index + 1): \(installed.pack.icons[index].apps.first ?? installed.pack.icons[index].names.first ?? "")")
                    continue
                }
                context.draw(image, in: CGRect(x: index % columns * size, y: (rows - 1 - index / columns) * size, width: size, height: size))
            }
            guard let picture = context.makeImage(), let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]) else { return 1 }
            try png.write(to: output)
            print("\(installed.pack.name): \(art.count) icons, \(failed) can’t be drawn. Saved \(output.path)")
            return failed == 0 ? 0 : 1
        } catch {
            print(error.localizedDescription)
            return 1
        }
    }
}
