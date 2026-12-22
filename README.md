# LaunchStation

**[launchstation.noahwilliams.cc](https://launchstation.noahwilliams.cc)**

A full-screen app launcher for macOS 26 and later, in place of the Apps app. It brings back Launchpad's pages and folders, and adds icon packs and the icon styles from iOS.

![LaunchStation with the Lion theme](site/shots/lion.jpg)

## Features

- **Pages and folders.** Hold down on an app to start editing. Then drag to rearrange, drop one app on another to make a folder, or hold at the edge to change page.
- **Four-finger gesture.** Swipe down with four fingers to open, up to close, without setting off Mission Control. Other swipes and pinches can be chosen in Settings.
- **Three themes.** Liquid Glass, Sequoia (the flat, blurred Launchpad) and Lion (dark linen). The linen is drawn by the app, not copied from Apple.
- **Icon packs.** Give any app a new icon. A pack is a folder with a JSON file and some images, and Settings can make you a starter pack. [docs/ICON-PACKS.md](docs/ICON-PACKS.md) explains the format.
- **A proper entrance.** Icons zoom in from the corners as Launchpad's did. With Reduce Motion on, it just appears.
- **Icon styles.** Default, Dark, Clear and Tinted, with your own tint color. They work with every icon pack. Without a pack, macOS draws them from the artwork each app ships.
- **Search.** Start typing. Initials (`fcp`) and partial words work too.
- **Hidden apps.** Right-click an app and choose Hide, or hold down on it and click its badge. Bring it back in Settings.
- **Export and import.** Save your pages, folders, hidden apps, grid, theme and icon style to a JSON file, and load it on another Mac.
- **Keyboard.** ⌥⌘L opens it from anywhere. Arrow keys, Return and Escape do what you'd expect.

An app that disappears while it updates goes back to the same place afterwards.

## Install

1. Download the zip from [Releases](https://github.com/Dalexen/LaunchStation/releases/latest) and move LaunchStation to Applications.
2. Open it. The app isn't notarized by Apple, so macOS blocks it the first time. Go to System Settings → Privacy & Security, and click **Open Anyway**.
3. To have the gesture ready after a restart, turn on **Open at login** in LaunchStation's settings.

LaunchStation lives in the menu bar and makes no network connections. Settings are in the menu bar icon, or in the buttons that appear when you hold down on an app.

### Permissions

LaunchStation doesn't need any, and doesn't ask for any. One extra uses the Accessibility permission: blocking swipes between Spaces while the launcher is open. To have it, turn it on in Settings → Gesture. macOS ties that permission to the exact copy of the app, so it has to be given again after an update, because the app isn't signed with an Apple developer certificate.

### Gestures macOS also uses

- **Pinching.** In macOS 27 a four-finger pinch opens Siri and Apps. If you choose a pinch for LaunchStation, it turns that one off while it's running, and back on when you quit or choose another gesture.
- **Mission Control, App Exposé and Show Desktop** are turned off while the launcher is open, and back on when it closes.

These are the switches in System Settings → Trackpad → More Gestures. If LaunchStation is ever cut off before it can turn them back on, it does so the next time it starts.

Outside LaunchStation, macOS keeps its own four-finger gestures. Four fingers down is free unless App Exposé is turned on. If you choose a swipe that macOS uses, LaunchStation's settings say so and link to Trackpad settings.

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

`--system-apps-only` shows only apps that come with macOS. `--log-gestures` logs each recognized gesture. `--no-launch` logs apps instead of opening them. `--demo-backdrop` hides your desktop, for screenshots. `--preview-pack` draws every icon of a pack into one picture.

## How it works

| Part | What it does |
| --- | --- |
| `LaunchStationCore` | Layout, search and gesture recognition. Pure Swift, unit tested. |
| `IconBridge` | Calls two private macOS frameworks: IconServices for themed icons, MultitouchSupport for the trackpad. |
| `LaunchStation` | The SwiftUI and AppKit app. |

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the parts work together.

The private frameworks are looked up at run time. If a macOS update removes them, icons fall back to filters and the gesture stops working, but the app still runs. Because of them, LaunchStation can't be on the Mac App Store.

Your layout is stored in `~/Library/Application Support/LaunchStation`.

## License

[MIT](LICENSE), copyright 2026–2027 Noah Williams. Not affiliated with Apple.
