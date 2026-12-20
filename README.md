# Zealot Snap

![Zealot Snap. Capture, mark up, paste. A capture with an arrow, text, a box, numbered steps and redaction](docs/images/hero.webp)

[![Latest release](https://img.shields.io/github/v/release/fasterv410/zealotsnap?label=release)](https://github.com/fasterv410/zealotsnap/releases/latest)
[![macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-black?logo=apple)](#install)
[![MIT license](https://img.shields.io/github/license/fasterv410/zealotsnap)](LICENSE)

A menu bar screenshot app for macOS 15 and later. Press `⇧⌘1`, pick what you want, and paste. You can mark up the image right inside the frame you captured. The app never connects to the internet, and your images stay on your Mac.

## Install

Works on Apple silicon and Intel Macs.

1. Download the `.dmg` file from [Releases](https://github.com/fasterv410/zealotsnap/releases/latest).
2. Open it and drag Zealot Snap to Applications.
3. Open the app. macOS shows a warning because the app is not notarized by Apple. Click Done.
4. Go to System Settings > Privacy & Security, scroll down and click **Open Anyway**.
5. Allow Screen Recording for Zealot Snap when the app asks.

If you would rather not do step 4, build the app from source instead.

To update, quit the app, drag the new version over the old one and repeat step 4. When you come from version 1.3 or earlier, or from your own build, also select Zealot Snap in the Screen Recording list, click the minus button and allow it again.

### Build from source

You need Xcode with Swift 6.2 or later and an Apple Development certificate in your Keychain.

```bash
git clone https://github.com/fasterv410/zealotsnap.git
cd zealotsnap
sh scripts/build-app.sh --install
```

The last command builds and signs the app, puts it in `~/Applications` in place of any earlier copy, and opens it. The first time, allow Screen Recording for Zealot Snap in System Settings.

## Capture

![Capturing a window with one click, and an area by dragging](docs/images/capture.webp)

Press `⇧⌘1`. The screen freezes, and you choose what to capture.

| Action | Result |
|---|---|
| Drag | Captures an area |
| Click | Captures a window |
| Enter | Captures the full screen |
| Esc | Cancels |

The image goes to the clipboard right away. Press Esc to close, then paste.

## Mark up

![The toolbar sits under the frame you captured](docs/images/markup.webp)

| Tool | What it does |
|---|---|
| Color | Sets the color for the other tools |
| Arrow, Pen, Box, Text | Draws arrows, freehand lines, boxes and text |
| Redaction | Covers information with a solid black bar |
| Spotlight | Highlights an area and dims the rest |
| Step | Places numbers 1, 2, 3 |
| Move frame | Drags the frame to capture another place on the same display |
| Crop | Trims the image |

- Enter, or the round button on the right: copies the marked-up image and closes. While you type text, the first Enter finishes the text.
- Esc: closes and leaves the clipboard as it is. If you just added a redaction, the redacted image is copied instead.
- `⌘Z` and `⇧⌘Z`: undo and redo.
- Delete: removes the selected item.

Once you close the frame, the image can no longer be edited.

## Saved images

![The menu bar panel with the newest captures at the top](docs/images/history.webp)

- Images are saved in `~/Pictures/ZealotSnap` as PNG files with your markup included. Names look like `Screen Shot 2569-10-05 at 4.30.23 PM.png`, using the Thai Buddhist year (2569 is 2026).
- They are deleted after 30 days. To keep one, rename or duplicate the file, and the app will leave it alone.
- The menu shows every saved image, newest first. Scroll for older ones. You can copy or delete an image, or drag it into another app.

## Settings

- **General:** change the shortcut, turn the capture sound on or off, open at login, clear all saved images.
- **About:** version and Check for updates. A downloaded app opens the Releases page. An app built from source compares itself with the commits in its source folder, so run `git pull` first.

## Develop

```bash
swift test
```

To make the `.dmg` file for a release:

```bash
sh scripts/release.sh
```

- `Sources/SnapCore`: model, geometry, rendering and history
- `Sources/ZealotSnap`: the app
- [docs/design.md](docs/design.md): design document (in Thai)
- [docs/adr](docs/adr): key decisions (in Thai)
- [CONTEXT.md](CONTEXT.md): glossary (in Thai)

To see how long the capture screen takes to appear after you press the shortcut:

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "com.nonserx.zealot-snap"'
```

## License

[MIT](LICENSE). You are free to use, change, fork and share it, including commercially, as long as you keep the copyright notice.

If you publish your own fork, replace `com.nonserx.zealot-snap` with your own bundle ID throughout the project.
