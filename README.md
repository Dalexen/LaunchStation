# LaunchStation

A full-screen app launcher for macOS 26 and later, in place of the Apps app. It brings back Launchpad's pages and folders, and adds the icon styles from iOS.

![LaunchStation](site/shots/light.jpg)

## Features

- **Pages and folders.** Drag to rearrange, drop one app on another to make a folder, hold at the edge to change page.
- **Four-finger gesture.** Swipe down with four fingers to open, up to close. Other swipes and pinches can be chosen in Settings.
- **Icon styles.** Default, Dark, Clear and Tinted, with your own tint color. Icons are drawn by macOS from the artwork each app ships.
- **Search.** Start typing. Initials (`fcp`) and partial words work too.
- **Hidden apps.** Right-click an app and choose Hide. Bring it back in Settings.
- **Export and import.** Save your pages, folders, hidden apps, grid and icon style to a JSON file, and load it on another Mac.
- **Keyboard.** ⌥⌘L opens it from anywhere. Arrow keys, Return and Escape do what you'd expect.

An app that disappears while it updates goes back to the same place afterwards.

## Install

1. Download the zip from [Releases](https://github.com/Dalexen/LaunchStation/releases/latest) and move LaunchStation to Applications.
2. Open it. The app isn't notarized by Apple, so macOS blocks it the first time. Go to System Settings → Privacy & Security, and click **Open Anyway**.
3. To have the gesture ready after a restart, turn on **Open at login** in LaunchStation's settings.

LaunchStation lives in the menu bar. It asks for no special permissions and makes no network connections.

### If the gesture also does something else

macOS has four-finger gestures of its own, and LaunchStation can't switch them off. Four fingers down is free unless App Exposé is turned on. If you choose a gesture that macOS uses, LaunchStation's settings say so and link to Trackpad settings.

## Build

Needs Xcode 26 or later.

```bash
swift test
scripts/build-app.sh
```

To try it without covering the screen or touching your saved layout:

```bash
build/LaunchStation.app/Contents/MacOS/LaunchStation --windowed --data-dir /tmp/launchstation-test
```

`--system-apps-only` shows only apps that come with macOS. `--log-gestures` logs each recognized gesture. `--no-launch` logs apps instead of opening them. `--demo-backdrop` hides your desktop, for screenshots.

## How it works

| Part | What it does |
| --- | --- |
| `LaunchStationCore` | Layout, search and gesture recognition. Pure Swift, unit tested. |
| `IconBridge` | Calls two private macOS frameworks: IconServices for themed icons, MultitouchSupport for the trackpad. |
| `LaunchStation` | The SwiftUI and AppKit app. |

The private frameworks are looked up at run time. If a macOS update removes them, icons fall back to filters and the gesture stops working, but the app still runs. Because of them, LaunchStation can't be on the Mac App Store.

Your layout is stored in `~/Library/Application Support/LaunchStation`.

## License

[MIT](LICENSE). Not affiliated with Apple.
