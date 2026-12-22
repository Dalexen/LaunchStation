import Foundation

/// Command-line options, for testing.
struct Options {
    /// Run in an ordinary window and never cover the screen, whatever the saved settings say.
    var windowed = false
    /// Keep layout and settings somewhere other than Application Support.
    var dataDirectory: URL?
    /// Show only apps that come with macOS.
    var systemAppsOnly = false
    /// Log recognized trackpad gestures.
    var logGestures = false

    /// Log apps instead of opening them.
    var noLaunch = false

    /// Draw a gradient instead of the blurred desktop, for screenshots.
    var demoBackdrop = false

    static let current = Options(CommandLine.arguments)

    init(_ arguments: [String]) {
        var rest = arguments.dropFirst()
        while let argument = rest.popFirst() {
            switch argument {
            case "--windowed": windowed = true
            case "--system-apps-only": systemAppsOnly = true
            case "--log-gestures": logGestures = true
            case "--demo-backdrop": demoBackdrop = true
            case "--no-launch": noLaunch = true
            case "--data-dir": dataDirectory = rest.popFirst().map { URL(fileURLWithPath: $0, isDirectory: true) }
            default: break
            }
        }
    }
}
