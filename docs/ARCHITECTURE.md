# How LaunchStation is put together

A guide for anyone reading or changing the code. Each type and function also explains itself where it is defined.

## Three targets

| Target | Role | Rule |
| --- | --- | --- |
| `LaunchStationCore` | Layout, search, settings, gesture recognition | No AppKit or SwiftUI, so everything can be unit tested |
| `IconBridge` | Objective-C wrapper around two private frameworks | Looks everything up at run time, and reports failure instead of crashing |
| `LaunchStation` | The app | Windows in AppKit, content in SwiftUI |

## From swipe to screen

1. `GestureCenter` receives raw touches on a private thread and feeds them to `GestureRecognizer`.
2. `AppDelegate` checks with `MissionControlWatcher` that Mission Control isn't open, then calls `LauncherController.show()`.
3. `LauncherController` places the panel and sets `Store.isShown`.
4. `LauncherView` sees the change and plays the opening.

## State

`Store` is the only owner of state. Views read it and call its methods; it never touches windows. It holds two layouts: `layout` is what is saved, and `preview` is the arrangement shown during a drag. A drag that is cancelled only has to drop the preview.

`Layout` is a plain value. Every change goes through `Store.edit` or `commit`, which save it. These rules always hold after a change, and a randomized test checks them:

- An app appears once: on a page, in a folder, or among the hidden apps.
- No page holds more than the grid has room for.
- There are no empty folders, and no empty pages unless the layout is empty.

An app that goes missing or is hidden leaves a `Slot` behind. Slots are used in reverse order, because each was measured after the apps before it had gone.

## Drawing

- `LauncherMetrics` and `GridMetrics` work out every position. Drawing and hit testing both use them, so they can't disagree.
- `PageStrip` holds all pages in one view and slides it with Core Animation. The slide runs in macOS's render server and stays smooth when the app is busy.
- `IconProvider` draws icons in the background and caches them by path, version, look and size.
- An icon pack replaces the first step. `PackLibrary` finds the icon for an app and describes it as a `PackArt`, which is part of the cache key. `PackRenderer` draws it, using only Core Graphics.
- Themes (`Look`) change surfaces, not structure. `Looks.swift` has one function for each kind of surface.

## Private API

| Used for | From | If it goes away |
| --- | --- | --- |
| Themed icons | IconServices | Icons are filtered with Core Image instead |
| Four-finger gestures | MultitouchSupport | The keyboard shortcut still works |
| Blocking Mission Control swipes | A private event type | Swiping up also opens Mission Control |

## Files

Everything is in `~/Library/Application Support/LaunchStation`:

- `layout.json` and `preferences.json` are written shortly after each change. A file that can't be read is renamed to end in `.damaged`, not overwritten.
- `Icon Packs` holds the packs the user added. [ICON-PACKS.md](ICON-PACKS.md) describes the format.
- `Layout Before Import.json` is the last layout that an import replaced.

## Icon packs aren't trusted

A pack may come from anyone. `IconPack.load` checks every name, path, color and size before anything is drawn, and refuses links, paths that lead out of the pack, and SVG features that could load something else. Installing copies only the files the manifest mentions, then checks the copy again.

## Testing by hand

Run a copy that can't cover your screen or touch your layout:

```bash
build/LaunchStation.app/Contents/MacOS/LaunchStation --windowed --no-launch --data-dir /tmp/launchstation-test
```
