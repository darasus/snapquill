<img src="Docs/icon.png" width="96" alt="Snapquill app icon">

# Snapquill

A native macOS menu bar app for capturing and annotating screenshots, copying text, and recording video or GIFs. Built with SwiftUI, AppKit, ScreenCaptureKit, and Vision. No account or telemetry. [Sparkle](https://sparkle-project.org/) handles in-app updates.

<p>
  <img src="Docs/menu.png" width="255" alt="Capture menu with Record Screen and recent images">
  <img src="Docs/editor.png" width="595" alt="Editor with a red arrow pointing at a sunset and grouped annotation tools">
</p>

## Get started

For a first install or an upgrade from 0.1.5 or earlier, download Snapquill from the [latest release](https://github.com/darasus/snapquill/releases/latest). Choose **arm64** for Apple silicon or **x64** for Intel. Open the DMG and drag Snapquill to Applications, or extract the ZIP. After that, choose **More (…) → Check for Updates…** to install new versions without opening a disk image.

### Build from source

Build with Xcode 26 or newer. Snapquill runs on macOS 14 and later. The build compiles [AppIcon.icon](Resources/AppIcon.icon) with Apple’s asset catalog compiler for Liquid Glass and older macOS versions.

```sh
git clone https://github.com/darasus/snapquill.git
cd snapquill
./Scripts/build.sh
open dist/Snapquill.app
```

Look for the overlapping snapshots in the menu bar. Choose a capture mode or use **More (…) → Open Image** to annotate an existing image. Screenshots and recordings require screen recording access. If prompted, enable Snapquill under **System Settings → Privacy & Security → Screen & System Audio Recording**, then quit and reopen the app.

The local build appears as **Snapquill Dev** and has in-app updates disabled. Its bundle ID and screen recording permission are separate from the signed release. macOS may ask again after an ad hoc rebuild.

If the switch is on but capture still fails after switching builds, quit Snapquill. In **Screen & System Audio Recording**, select the stale Snapquill entry, click **−**, then click **+** and select the installed copy in Applications. Reopen that copy and try **Capture Area**.

## Capture

| Default shortcut | Action |
| --- | --- |
| ⌥ ⇧ ⌘ 4 | Drag to capture an area |
| ⌥ ⇧ ⌘ 5 | Click a window to capture it without its shadow |
| ⌥ ⇧ ⌘ 3 | Capture the main display |
| ⌥ ⇧ ⌘ 6 | Select an area and copy recognized text |
| ⌥ ⇧ ⌘ 7 | Open the recording picker or stop a recording |

Type to filter actions in the menu. Use ↑ and ↓ to select, Return to run, and Escape to clear your search or close the menu. Press Escape to cancel an interactive selection. Click **Settings** in the footer or press **⌘,**.

## Record the screen

<img src="Docs/recording.png" width="640" alt="Recording picker with a resizable selection, Video and GIF options, pointer and system audio controls, and Record button">

1. Choose **Record Screen** or press **⌥⇧⌘7**. Use the full display or drag to select an area. Drag inside the selection to move it, or drag a corner to resize it.
2. Choose **Video** for an H.264 MP4 at up to 30 fps or **GIF** for a silent loop at up to 10 fps and 1280 pixels on the longest side. Snapquill remembers your last format. Searching for “gif” or “video” selects that format.
3. Choose whether to show the pointer. For video, you can also turn on system audio. Click **Record** or press Return to start.
4. Click Stop in the floating controls or menu bar, or press **⌥⇧⌘7** again. Choose a filename and location in the Save dialog. Recordings use the folder in Capture settings as the starting location. When history is enabled, saved MP4s and GIFs appear in Recent. Discarding a recording leaves it out of history.

## Settings

- **General** lets you follow the system appearance or choose Light or Dark, launch at login, and check screen recording access.
- **Capture** controls the screenshot pointer, window shadows, clipboard, and automatic PNG saves to a folder of your choice.
- **Preview & History** lets you choose between a floating preview, the editor, or neither. Set the preview corner and dismissal time, choose how long to keep captures, or clear history.
- **Shortcuts** lets you assign a global shortcut to each capture mode. Click a shortcut, then press a key combination with ⌘, ⌥, or ⌃, or a function key. Escape cancels. Delete clears the assignment. If another app owns a shortcut, try a different combination.
- **Updates** lets you check for a new version or enable daily checks. A blue dot beside Settings marks an available update. Save and close open editors and finish any recording. Choose **Update…**, then **Install Update** and **Install and Relaunch**. Snapquill downloads the correct ZIP for your Mac and verifies it before installation.

<img src="Docs/settings.png" width="640" alt="General settings with appearance, launch at login, and screen recording permissions">

## Work with a screenshot

<img src="Docs/preview.png" width="316" alt="Floating screenshot preview with pin, annotate, save, and copy controls">

- **Preview** — Click the image to annotate it, drag it to another app, or use the buttons to pin, save, or copy. A pinned image floats above other windows. Hover over it to reveal the close button.
- **Compose** — Crop with **C**, use the photo-plus button to insert another image, or open Background to choose a gradient or solid color, padding, corner radius, and shadow.
- **Annotate** — Use **R** for rectangle, **F** for filled rectangle, **E** for ellipse, **L** for line, **A** for arrow, **P** for pen, and **H** for highlighter. Hold Shift to draw a square, circle, or horizontal or vertical stroke. Use the controls on the right for color, size, dashed lines, and arrowheads.
- **Explain** — Click with **N** to place numbered steps. Drag with **S** to spotlight a region. Use **T** to add text, Return to commit it, and Escape to cancel.
- **Hide details** — Choose the checkerboard and open the effect menu for Pixelate (**M**), Blur (**B**), or opaque Redact (**X**). Use Redact for sensitive information.
- **Adjust** — Choose Select (**V**) to move an annotation, drag its handles, change its style, or delete it. Double-click a text label to edit it. Inserted images keep their proportions unless you hold Shift.
- **Export** — Use ⌘Z to undo and ⇧⌘Z to redo. Press ⌘S to save a PNG or ⌘Return to copy and close. Closing the editor discards unsaved edits.
- **Recent** — The menu shows the eight newest captures. Choose **Show All** for the full gallery, newest first. Click a screenshot to edit the original or a recording to open it in your default app. Drag a capture to another app or right-click to save a copy or remove it from history.

## Privacy

Snapquill uses the macOS screenshot utility and processes text locally with Vision. It removes its temporary capture file after reading it. Text captures go to the clipboard and skip image history. Opening an existing file in the editor does not add it to history.

History is on by default and respects the existing **Keep recent captures** preference. Snapquill saves original screenshots, saved MP4s and GIFs, and small thumbnails in `~/Library/Application Support/org.snapquill.Snapquill/History/`. This works even when automatic PNG saving is off. History starts with new captures and does not import old exports.

In **Settings → Preview & History**, choose 1, 7, 30 (default), or 90 days, or **Forever**. Snapquill removes expired copies while running and at the next launch. Recordings can take up considerable disk space. Clearing or turning off history removes history copies and thumbnails. Files you saved separately stay in place.

Recordings use ScreenCaptureKit. System audio is off by default. Snapquill never records the microphone. Video encoding and GIF conversion happen locally. Snapquill removes the temporary recording files after you save or discard the result.

Sparkle checks a signed update feed on GitHub. Automatic checks are off by default. Checks send no captures or clipboard contents. You decide when to download and install an update.

Redaction is flattened into exported images. **The original remains unredacted** in Recent, any pinned preview, and any automatic save or clipboard copy made before editing. Turn off automatic saves and copies before capturing sensitive information.

## Development

Open `Package.swift` in Xcode, or run `swift test` from the repository root. The tests exercise rendering, crop coordinates, undo and redo, history, file collisions, capture arguments, MP4 encoding, and GIF timing using generated frames without capturing your screen. For manual testing, build and run the app bundle to give macOS a consistent app identifier.

## Releases

Every push to `main`, including a merged pull request, triggers the [release workflow](.github/workflows/release.yml). It tests the new tip of `main`, builds both architectures, verifies the DMGs and ZIPs, tags that commit, and publishes one GitHub Release with generated notes and `SHA256SUMS.txt`. Open pull requests run tests and build the local app without signing credentials.

The first version is `0.1.0`. Each new release increments the highest stable tag’s patch number. To start a new minor or major series, raise `CFBundleShortVersionString` in `Resources/Info.plist`. The workflow stamps both version fields in the packaged apps and leaves the source tree unchanged.

If upload fails, rerun the failed workflow. It resumes the draft for the same tag and leaves already published releases intact. To test versioning, update signatures and release retries locally without publishing, run `./Scripts/test-release.sh`.

### In-app updates

The workflow signs the final notarized ZIPs and publishes two signed Sparkle feeds, `appcast-arm64.xml` and `appcast-x64.xml`, alongside them in the same release. The app reads its feed from the latest GitHub release. The release fails if a ZIP signature cannot be verified with the public key in the app.

The repository’s `SPARKLE_PRIVATE_KEY` Actions secret holds the base64-encoded Sparkle signing key. Keep a secure backup of the matching Keychain item (account `org.snapquill.Snapquill`). The public key is `SUPublicEDKey` in [Info.plist](Resources/Info.plist). Preserve this key pair across releases so installed versions can verify future updates.

### Apple signing and notarization

New GitHub releases require a Developer ID Application signature and Apple notarization. The workflow signs the app with hardened runtime, signs the DMG, submits it to Apple, and staples and validates the tickets for both the DMG and the app in the ZIP.

To configure a repository, export your Developer ID Application certificate and private key as a password-protected .p12 in Keychain Access. Run the following in Terminal from the repository root.

```sh
./Scripts/setup-signing.sh /path/to/Certificates.p12
```

Check the displayed repository name before continuing. Enter the export password, Apple Account email, and an [app-specific password](https://account.apple.com/). The script checks the credentials with Apple and stores the following GitHub Actions secrets in that repository.

| Secret | Value |
| --- | --- |
| `MAC_CSC_LINK` | Base64-encoded Developer ID Application certificate and private key exported as a .p12 |
| `MAC_CSC_KEY_PASSWORD` | Export password for the .p12, if set |
| `APPLE_ID` | Apple account email |
| `APPLE_APP_SPECIFIC_PASSWORD` | App-specific password for notarization |
| `APPLE_TEAM_ID` | Apple Developer team ID |

Incomplete credentials or a failed notarization stop publication. Keep the certificate and credentials out of the repository.

[MIT license](LICENSE)
