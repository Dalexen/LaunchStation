# Making an icon pack

An icon pack is a folder with a name ending in `.iconpack`. It holds a `pack.json` and any images it uses. No code, no tools to install.

LaunchStation doesn't come with any packs. [Example.iconpack](Example.iconpack) is a small one to look at, with one icon for each material.

## Quick start

1. In LaunchStation's Settings, go to **Icon Packs** and choose **Create a Starter Pack**. You get a small pack that already works, plus a text file listing your apps' identifiers and the built-in glyphs.
2. Finder shows the pack as one file. Right-click it and choose **Show Package Contents** to edit it.
3. Choose **Add Icon Pack** to install it. Add it again after each change; it replaces the previous copy.

To share a pack, compress it in Finder and send the zip. Whoever gets it can open it and double-click the pack.

## pack.json

```json
{
  "format": 1,
  "id": "com.example.pastel",
  "name": "Pastel",
  "author": "Your name",
  "about": "Soft colors.",
  "style": "flat",
  "others": "restyle",
  "icons": [
    { "apps": ["com.apple.Notes"], "image": "notes.png", "darkImage": "notes-dark.png" },
    { "apps": ["com.apple.mail"], "glyph": "envelope", "background": ["#A0D8FF", "#5AA9F0"] },
    { "apps": ["com.example.app*"], "names": ["Example"], "glyph": "star.svg", "background": ["#FFB3C7"], "color": "#5A1030" }
  ]
}
```

| Key | | Meaning |
| --- | --- | --- |
| `format` | required | Always `1` |
| `id` | required | Unique to your pack. Letters, digits, dots and dashes. Installing a pack replaces one with the same id |
| `name` | required | Shown in the menu |
| `author`, `about` | | Shown in Settings |
| `style` | `flat` | `flat` or `skeuomorphic`. How recipes are drawn |
| `others` | `restyle` | What happens to apps you don't cover. `restyle` puts their own icon in your pack's shape and finish. `original` leaves it alone |
| `icons` | required | The list of icons |

## Icons

Each icon says which apps it is for, and is either an image or a recipe.

**Which apps**

- `apps` lists bundle identifiers. End one with `*` to match everything that starts the same way. The most specific match wins.
- `names` lists app names. It is used when no identifier matches.

To find an identifier, look in the starter pack's list, or run `mdls -name kMDItemCFBundleIdentifier /Applications/Example.app`.

**An image** is drawn exactly as it is.

- `image`: PNG, JPEG, HEIC, WebP, TIFF, ICNS or SVG. 1024 × 1024 is best.
- `darkImage`: used for the Dark icon style, if you have one.

Images can be any shape. To line up with other icons, keep the artwork in the middle 824 × 824 and leave the rest clear.

**A recipe** is a glyph on a background. LaunchStation adds the shape, light and shadow, and works out the dark, clear and tinted versions.

- `glyph`: an SVG file in your pack, or the name of [a built-in glyph](../Resources/IconPacks/Glyphs) such as `envelope`.
- `background`: one to four colors, from top to bottom.
- `color`: the glyph's color. White if you leave it out.
- `material`: for the skeuomorphic style. `gloss`, `glass`, `metal`, `paper`, `leather`, `wood` or `linen`.

## Drawing glyphs

Use an SVG with `viewBox="0 0 100 100"`. That square is the whole tile, so keep most glyphs between 20 and 80.

- `currentColor` becomes the icon's `color`.
- `var(--background)` becomes the background color, for details that look cut out.
- Any other color stays as you wrote it.

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
  <circle cx="50" cy="50" r="30" fill="currentColor"/>
  <circle cx="50" cy="50" r="12" fill="var(--background)"/>
</svg>
```

Convert text to outlines. Styles, scripts, embedded images and links to other files aren't allowed.

## Checking a pack

This draws every icon into one picture and names any that can't be drawn:

```bash
/Applications/LaunchStation.app/Contents/MacOS/LaunchStation --preview-pack "My Icons.iconpack" preview.png --style dark
```

`--style` can be `light`, `dark`, `clear` or `tinted`.

If a pack can't be added, LaunchStation says what is wrong and which icon it is about.

## Limits and safety

- Up to 5,000 icons, 10 MB per file and 300 MB in all. SVG files can be up to 1 MB.
- Every file has to be inside the pack. Links and paths that lead out of it are refused.
- Only `pack.json` and the files it mentions are installed.
- A pack holds pictures and never runs code.

Only share artwork you have the right to share. App names and logos belong to their owners.
