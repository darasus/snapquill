<img src="Docs/icon.png" width="96" alt="Snapquill app icon">

# Snapquill

A native macOS menu bar app for capturing and annotating screenshots, copying text, and recording video or GIFs. Built with SwiftUI, AppKit, ScreenCaptureKit, and Vision. No telemetry or required account. Cloud sharing is optional and self-hosted. [Sparkle](https://sparkle-project.org/) handles in-app updates.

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

Look for the overlapping snapshots in the menu bar. **More (…)** also opens editable projects and videos, restores the last preview, unlocks pins, and temporarily covers desktop icons without changing Finder settings. Choose a capture mode or use **More (…) → Open Image** to annotate an existing image. Screenshots and recordings require screen recording access. If prompted, enable Snapquill under **System Settings → Privacy & Security → Screen & System Audio Recording**, then quit and reopen the app.

The local build appears as **Snapquill Dev** and has in-app updates disabled. Its bundle ID and screen recording permission are separate from the signed release. macOS may ask again after an ad hoc rebuild.

If the switch is on but capture still fails after switching builds, quit Snapquill. In **Screen & System Audio Recording**, select the stale Snapquill entry, click **−**, then click **+** and select the installed copy in Applications. Reopen that copy and try **Capture Area**.

## Capture

| Default shortcut | Action |
| --- | --- |
| ⌥ ⇧ ⌘ 1 | Open All-in-One |
| ⌥ ⇧ ⌘ 2 | Capture the last selected area again |
| ⌥ ⇧ ⌘ 4 | Drag to capture an area |
| ⌥ ⇧ ⌘ 5 | Click a window to capture it without its shadow |
| ⌥ ⇧ ⌘ 3 | Capture the main display |
| ⌥ ⇧ ⌘ 6 | Copy recognized text or a QR payload from an area |
| ⌥ ⇧ ⌘ 7 | Open the recording picker or stop a recording |
| ⌥ ⇧ ⌘ 8 | Start or finish a scrolling capture |
| ⌥ ⇧ ⌘ 9 | Take a timed screenshot |
| ⌥ ⇧ ⌘ 0 | Freeze the screen before selecting an area |

Use ↑ and ↓ in the menu to select a capture mode, Return to run it, and Escape to close the menu. Press Escape to cancel an interactive selection. Click **Settings** in the footer or press **⌘,**.

**All-in-One** opens a frozen view. Choose the action, drag out a rectangle, or enter dimensions in points and click **Set Size**. Set a ratio to constrain the selection. Drag inside the selection to move it. **Reset** clears it. Choosing **Record Screen** continues into the recorder with the selected area. The last rectangle is stored locally for repeat captures.

**Capture Area** samples the live screen after selection. Use **Freeze Screen** for hover states or moving content. The magnifier uses the initial frame. **Self-Timer** waits 3, 5 or 10 seconds after you confirm. Click the countdown in the menu bar to cancel.

**Scrolling Capture** stitches overlapping sections as you scroll manually. Choose Down or Right, exclude fixed headers and scrollbars, then click **Start**. Scroll slowly in one direction. If you see “Scroll back”, return to the last matching region before continuing. Click **Stop** in the menu bar to finish. Repeating patterns, animation or large jumps can cause mismatches. Output is capped at 32,768 pixels along the scroll axis and 64 megapixels.

## Record the screen

<img src="Docs/recording.png" width="640" alt="Recording picker with a resizable selection, Video and GIF options, pointer and system audio controls, and Record button">

1. Choose **Record Screen** or press **⌥⇧⌘7**. Click the display icon to select a window, record the entire display, or drag to select an area. Move the selection or resize it by dragging its corners.
2. Select **Video** for H.264 MP4 or **GIF** for a silent loop up to 10 fps and 1280 pixels on the longest side. Snapquill remembers the format. The speaker and pointer buttons control system audio and cursor visibility.
3. Click the sliders for resolution, frame rate, quality, microphone, camera inset, command shortcuts, desktop cleanup, Do Not Disturb, and pointer effects. Microphone and camera are optional for video. Each requests its own macOS permission. **Show shortcuts** needs Accessibility permission and displays a limited set of Command shortcuts without recording ordinary typed text.
4. For display or region video, **Smart zoom** zooms in on clicks. **Edit pointer effects before saving** lets you review smoothing, click highlights, zoom and pointer size before adding the camera and microphone. Window recording uses native click highlighting on macOS 15 and later.
5. Press Return or click **Record**. Stop from the floating controls, the menu bar, or **⌥⇧⌘7**. Choose a filename and location. History stores saved recordings only. With floating preview enabled you can open, reveal, drag, share, or edit the recording.

### Do Not Disturb

Set up two Apple Shortcuts named **Snapquill Focus On** and **Snapquill Focus Off** using the **Set Focus** action. The first turns Do Not Disturb on, the second turns it off. Snapquill runs these only when the recording option is enabled. If you use a different Focus or want to preserve an existing one, customize those shortcuts to restore it.

### Edit video

Use **More (…) → Edit Video**, the scissors in a recording preview, or right-click a video in History. Adjust the start and end, framing, padding, background, animated zoom target and motion blur. Preview and export to a new MP4. Pointer effects are baked into the saved recording. Exporting a new file leaves the original intact.

## Settings

- **General** lets you follow the system appearance or choose Light or Dark, launch at login, and check screen recording access.
- **Capture** controls the screenshot pointer, window shadows, clipboard, PNG or JPEG output, JPEG quality and automatic saves. Filename templates accept {date} and {time}. History and clipboard images remain PNG.
- **Preview & History** lets you choose between a floating preview, the editor, or neither. Set the preview corner, size and dismissal time, choose how long to keep captures, or clear history.
- **Shortcuts** lets you assign a global shortcut to each capture mode. Click a shortcut, then press a key combination with ⌘, ⌥, or ⌃, or a function key. Escape cancels. Delete clears the assignment. If another app owns a shortcut, try a different combination.
- **Sharing** connects to an optional [Snapquill sharing server](Sharing/README.md).
- **Updates** lets you check for a new version or enable daily checks. A blue dot beside Settings marks an available update. Save and close open editors and finish any recording. Choose **Update…**, then **Install Update** and **Install and Relaunch**. Snapquill downloads the correct ZIP for your Mac and verifies it before installation.

<img src="Docs/settings.png" width="640" alt="General settings with appearance, launch at login, and screen recording permissions">

## Work with a screenshot

<img src="Docs/preview.png" width="316" alt="Floating screenshot preview with pin, annotate, save, and copy controls">

- **Preview** — Click the image to annotate it, drag it to another app, or use the buttons to pin, save, or copy. A pinned image floats above other windows. Right-click a pin for size, opacity, and click-through mode. Click the pin and use arrow keys to move it. Hold Shift to move ten points. Swipe sideways over a preview to dismiss it. **More → Restore Preview** reopens the most recent preview during this session.
- **Compose** — Crop with **C**, use the photo-plus button to insert another image, or open Background to choose a gradient, solid color or photo, padding, alignment, canvas ratio, corner radius and shadow. Save reusable styles from **Presets**. **Auto Align** estimates the foreground from the source image’s margins. Use the crop ratio control to constrain a crop.
- **Annotate** — Use **R** for rectangle, **F** for filled rectangle, **E** for ellipse, **L** for line, **A** for arrow, **P** for pen, and **H** for highlighter. Hold Shift to draw a square, circle, or horizontal or vertical stroke. Use the controls on the right for color, size, dashed lines, and arrowheads.
- **Explain** — Click with **N** to place numbered steps. Drag with **S** to spotlight a region. Use **T** to add text, Return to commit it, and Escape to cancel.
- **Hide details** — Choose the checkerboard and open the effect menu for Pixelate (**M**), Blur (**B**), or opaque Redact (**X**). Use Redact for sensitive information.
- **Adjust** — Choose Select (**V**) to move an annotation, drag its handles, change its style, or delete it. Double-click a text label to edit it. Inserted images keep their proportions unless you hold Shift.
- **Image actions** — Open the editor’s ellipsis menu to rotate, flip, resize, recognize text or QR codes, or save an editable .snapquill project. Transforming combines the current layers. Undo restores them. Select a text annotation to change the typeface.
- **Export** — Use ⌘Z to undo and ⇧⌘Z to redo. Press ⌘S to save an image or ⌘Return to copy and close. Closing the editor discards unsaved edits.
- **Recent** — The menu shows the eight newest captures. Choose **Show All** for the full gallery, newest first. Filter by Images, Video or GIF. Click a screenshot to edit the original or a recording to open it in your default app. Drag a capture to another app or right-click to save a copy or remove it from history.

## Automation

Open a URL from a launcher, script or Apple Shortcut. For example, run `open 'snapquill://capture'` to open All-in-One. Available actions include **capture**, **area**, **screen**, **window**, **repeat**, **freeze**, **scroll**, **timer**, **text**, **record**, **edit**, **history**, and **settings**. Use **snapquill-dev** as the scheme for local builds. External capture requests require confirmation. URLs cannot upload files or read arbitrary paths.

## Privacy

Snapquill uses ScreenCaptureKit and the macOS screenshot utility. Text and QR recognition run locally in Vision. QR codes take precedence and their contents are copied as plain text. It removes its temporary capture file after reading it. Text captures go to the clipboard and skip image history. Opening an existing file in the editor does not add it to history.

History is on by default and respects the existing **Keep recent captures** preference. Snapquill saves original screenshots, saved MP4s and GIFs, and small thumbnails in `~/Library/Application Support/org.snapquill.Snapquill/History/`. This works even when automatic PNG saving is off. History starts with new captures and does not import old exports.

In **Settings → Preview & History**, choose 1, 7, 30 (default), or 90 days, or **Forever**. Snapquill removes expired copies while running and at the next launch. Recordings can take up considerable disk space. Clearing or turning off history removes history copies and thumbnails. Files you saved separately stay in place.

Recordings use ScreenCaptureKit. System audio, microphone, camera and shortcut display are off by default. Pointer effects process motion and click data in memory during the recording and export. Video encoding and GIF conversion happen locally. Snapquill removes the temporary recording files after you save or discard the result.

Sparkle checks a signed update feed on GitHub. Automatic checks are off by default. Checks send no captures or clipboard contents. You decide when to download and install an update.

**Copy Share Link** asks for confirmation before uploading an image or recording to your configured server. Anyone with the link can view it for seven days with the included server. Removing history does not remove a shared copy.

Redaction is flattened into exported images. **Never send an editable project to conceal content.** Projects retain the original pixels and annotation layers. **The original remains unredacted** in Recent, any pinned preview, and any automatic save or clipboard copy made before editing. Turn off automatic saves and copies before capturing sensitive information.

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
