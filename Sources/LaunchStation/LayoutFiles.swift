import AppKit
import LaunchStationCore
import UniformTypeIdentifiers

extension Store {
    /// File panels can't appear above the full-screen launcher, so it closes first.
    private func prepareForPanel() {
        onDismiss()
        NSApp.activate()
    }

    /// Asks where to save, then writes the layout file.
    func exportLayout() {
        prepareForPanel()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "LaunchStation Layout.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try exportData().write(to: url, options: .atomic) } catch { NSAlert(error: error).runModal() }
    }

    /// Asks for a layout file and replaces the current layout, keeping a copy of the old one.
    func importLayout() {
        prepareForPanel()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a layout exported from LaunchStation. It replaces your current layout, theme and icon style."
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            // Importing replaces everything, so leave a way back.
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try exportData().write(to: directory.appending(path: "Layout Before Import.json"), options: .atomic)
            let missing = try importData(data)
            let alert = NSAlert()
            alert.messageText = "Layout Imported"
            var text = "Your previous layout was saved as “Layout Before Import” in LaunchStation’s data folder."
            if !missing.isEmpty {
                let names = missing.prefix(8).joined(separator: ", ") + (missing.count > 8 ? ", and \(missing.count - 8) more" : "")
                text = "Not installed on this Mac: \(names). They’ll take their places if you install them.\n\n" + text
            }
            alert.informativeText = text
            alert.runModal()
        } catch { NSAlert(error: error).runModal() }
    }

    /// Asks for an icon pack, then installs it.
    func addPack() {
        prepareForPanel()
        let panel = NSOpenPanel()
        panel.message = "Choose an icon pack. Its name ends in .iconpack."
        panel.prompt = "Add"
        // Before macOS knows the file type, a pack looks like an ordinary folder.
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        installPack(url, asking: false)
    }

    /// Installs a pack and starts using it. Asks first if it was opened from elsewhere, such as Finder.
    func installPack(_ url: URL, asking: Bool) {
        prepareForPanel()
        do {
            let pack = try packs.inspect(url)
            if asking {
                let alert = NSAlert()
                alert.messageText = "\(packs.pack(pack.id) == nil ? "Add" : "Replace") the icon pack “\(pack.name)”?"
                alert.informativeText = [pack.author.isEmpty ? "" : "By \(pack.author).", "\(pack.icons.count) \(pack.icons.count == 1 ? "icon" : "icons").", pack.about].filter { !$0.isEmpty }.joined(separator: " ")
                alert.addButton(withTitle: packs.pack(pack.id) == nil ? "Add" : "Replace")
                alert.addButton(withTitle: "Cancel")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            preferences.theme.pack = try packs.install(url).id
        } catch { NSAlert(error: error).runModal() }
    }

    /// Moves a pack to the Trash. If it was in use, the icons that match the theme come back.
    func removePack(_ installed: PackLibrary.Installed) {
        do {
            try packs.remove(installed.id)
            if preferences.theme.pack == installed.id { preferences.theme.pack = IconTheme.matchTheme }
        } catch { NSAlert(error: error).runModal() }
    }

    /// Asks where to put a starter pack, writes it and shows it in Finder.
    func createStarterPack() {
        prepareForPanel()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "My Icons.iconpack"
        panel.message = "Makes a small working pack to build on, with a list of your apps."
        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.pathExtension != IconPack.fileExtension { url.appendPathExtension(IconPack.fileExtension) }
        do {
            // The save panel already asked about replacing. The old one goes to the Trash, not for good.
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            try packs.writeStarter(to: url, apps: Array(apps.values))
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch { NSAlert(error: error).runModal() }
    }

    /// Resets the layout if the user agrees.
    func confirmReset() {
        prepareForPanel()
        let alert = NSAlert()
        alert.messageText = "Reset the layout?"
        alert.informativeText = "Apps go back to alphabetical order. Your folders are removed and hidden apps are shown again."
        alert.addButton(withTitle: "Reset").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { resetLayout() }
    }
}
