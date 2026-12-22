import AppKit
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
        panel.message = "Choose a layout exported from LaunchStation. It replaces your current layout and icon style."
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
