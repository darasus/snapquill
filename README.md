# Snapquill

A native macOS menu bar app for capturing screenshots, marking them up, and copying text from the screen. Built with SwiftUI, AppKit, and Vision. No account, telemetry, or third-party dependencies.

<p>
  <img src="Docs/menu.png" width="255" alt="Capture menu showing a three-second delay and recent images">
  <img src="Docs/editor.png" width="595" alt="Editor with a red arrow pointing at a sunset and a floating annotation palette">
</p>

## Get started

Build on macOS 14 or later with Xcode 16 or newer and the Xcode command line tools.

```sh
git clone https://github.com/darasus/snapquill.git
cd snapquill
./Scripts/build.sh
open dist/Snapquill.app
```

Look for the viewfinder icon in the menu bar. Choose a capture mode or use **More (…) → Open Image** to annotate an existing image. The first screenshot requires screen recording access. If prompted, enable Snapquill under **System Settings → Privacy & Security → Screen & System Audio Recording**, then quit and reopen the app.

The build script creates an ad hoc signed app for local use. If you move the app, do it before granting permission. macOS may ask again after a rebuild.

## Capture

| Shortcut | Action |
| --- | --- |
| ⌥ ⇧ ⌘ 4 | Drag to capture an area |
| ⌥ ⇧ ⌘ 5 | Click a window to capture it without its shadow |
| ⌥ ⇧ ⌘ 3 | Capture the main display |
| ⌥ ⇧ ⌘ 6 | Select an area and copy recognized text |

With the menu open, use the arrow keys to select a mode and Return to start. Click the timer to set a 3, 5, or 10 second delay. Click the menu bar countdown to cancel it. Press Escape to cancel an interactive selection. If another app owns a shortcut, use the menu instead.

## Work with a screenshot

<img src="Docs/preview.png" width="316" alt="Floating screenshot preview with pin, annotate, save, and copy controls">

- **Preview** — Click the image to annotate it, drag it to another app, or use the buttons to pin, save, or copy. A pinned image floats above other windows. Hover over it to reveal the close button.
- **Annotate** — Draw arrows, boxes, or freehand strokes. Drag the solid rectangle over sensitive content to cover it with black. Select the color circle to change the ink or stroke width. For text, choose **Aa**, click the image, type, and press Return. Escape cancels the label. Drag with the crop tool to keep the highlighted area.
- **Export** — Use ⌘Z to undo and ⇧⌘Z to redo. Press ⌘S to save a PNG or ⌘Return to copy and close. Closing the editor discards unsaved edits.
- **Recent** — Click a thumbnail to edit the original, drag it to another app, or right-click for more actions. Choose **More (…) → Settings** to control clipboard copying, automatic Desktop saves, and capture history.

## Privacy

Snapquill uses the macOS screenshot utility and processes text locally with Vision. It removes its temporary capture file after reading it. Text captures go to the clipboard and skip image history. Recent keeps up to eight original images in memory. Clear it from the menu, disable it in settings, or quit the app.

Redaction is flattened into exported images. **The original remains unredacted** in Recent, any pinned preview, and any automatic save or clipboard copy made before editing. Turn off automatic saves and copies before capturing sensitive information.

## Development

Open `Package.swift` in Xcode, or run `swift test` from the repository root. The tests exercise rendering, crop coordinates, undo and redo, history, file collisions, and capture arguments without taking a screenshot. For manual testing, build and run the app bundle to give macOS a consistent app identifier.

This initial version focuses on still images. Video recording, scrolling capture, and hosted sharing are outside its current scope.

[MIT license](LICENSE)
