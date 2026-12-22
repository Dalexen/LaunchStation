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
4. `PageStrip` sees the change and plays the opening, while `GestureSwitches` turns off the macOS gestures that would get in the way.

## State

`Store` is the only owner of state. Views read it and call its methods; it never touches windows. It holds two layouts: `layout` is what is saved, and `preview` is the arrangement shown during a drag. A drag that is cancelled only has to drop the preview.

`Layout` is a plain value. Every change goes through `Store.edit` or `commit`, which save it. These rules always hold after a change, and a randomized test checks them:

- An app appears once: on a page, in a folder, or among the hidden apps.
- No page holds more than the grid has room for.
- There are no empty folders, and no empty pages unless the layout is empty.

An app that goes missing or is hidden leaves a `Slot` behind. Slots are used in reverse order, because each was measured after the apps before it had gone.

## Drawing

- `LauncherMetrics` and `GridMetrics` work out every position. Drawing and hit testing both use them, so they can't disagree.
- `PageStrip` gives each page its own view and keeps it as a finished picture. Sliding, zooming and fading are Core Animation's work, in macOS's render server, so the app has almost nothing to do during them.
- Don't animate anything in `LauncherView` that runs while opening or turning pages. SwiftUI redraws the whole window for each frame of it. For the same reason an icon shouldn't read `Store.page` or `Store.isShown`.
- `IconProvider` draws icons in the background and caches them by path, version, look and size.
- An icon pack replaces the first step. `PackLibrary` finds the icon for an app and describes it as a `PackArt`, which is part of the cache key. `PackRenderer` draws it, using only Core Graphics.
- Themes (`Look`) change surfaces, not structure. `Looks.swift` has one function for each kind of surface.

## Clicks

`ClickGuard` decides whether an app opens. The mouse has to go down and up in one spot, on an open launcher whose pages stand still, with no four-finger gesture under way. `ItemShape` limits a click to the icon and its name, and a click anywhere else is a click on nothing, which closes the launcher.

## Private API

| Used for | From | If it goes away |
| --- | --- | --- |
| Themed icons | IconServices | Icons are filtered with Core Image instead |
| Four-finger gestures | MultitouchSupport | The keyboard shortcut still works |
| Turning off macOS's gestures | The Dock's settings in HIServices, and a Spotlight setting | macOS reacts to the same gesture too |
| Blocking swipes between Spaces | A private event type, with the Accessibility permission | Swiping sideways changes Space |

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
