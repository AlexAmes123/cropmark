# Cropmark

<p align="center">
  <img src="docs/assets/app-icon-preview.png" alt="Cropmark macOS app icon" width="128" height="128" />
</p>

Cropmark is a local macOS screenshot capture and annotation app written in Swift with zero external dependencies. It runs from the menu bar, freezes the display during selection, edits on a native CoreGraphics canvas, and exports Retina PNG or JPEG images without any cloud service.

![Cropmark editor window showing the unified toolbar, darkroom dot-grid canvas, floating zoom HUD, and backdrop inspector](docs/assets/editor-window.png)

## What Cropmark does

Cropmark splits capture, annotation, and presentation into one fast local loop.

- **Frozen display capture.** `ScreenCaptureKit` captures the display at native backing scale before selection begins, so menus and hover states stay visible while you drag.
- **Precision capture overlay.** An 8x pixel loupe shows individual screen pixels and the hex color under the cursor. Press `C` during capture to copy the hex color, press `Space` before dragging to snap to windows, hold `Space` while dragging to reposition the selection box, and hold `Shift` to lock a 1:1 square.
- **Native CoreGraphics canvas.** Live editing and final file export share one function (`DocumentRenderer.draw`), so the exported PNG matches the canvas pixel for pixel. Trackpad pinch-to-zoom, two-finger scroll pan, and `Space` drag pan run directly in AppKit (`CanvasNSView`).
- **Ten focused annotation tools.** Select and transform (`V`), non-destructive crop (`C`), curved or straight tapered arrows (`A`), rectangles (`R`), ellipses (`O`), multiply highlighter (`H`), midpoint-smoothed pen (`P`), inline text (`T`), auto-incrementing step badges (`N`), and pixelate or Gaussian blur redaction (`B`).
- **True pixel redaction.** Redaction filters the underlying image pixels via CoreImage (`CIPixellate` and `CIGaussianBlur`) with a deterministic CPU fallback, and bakes the redacted pixels into the exported image.
- **Studio backdrops.** Add curated gradient or solid backdrops, padding, corner radius, two-layer elevation shadows, inset borders, and aspect ratio framing (`Auto`, `16:9`, `4:3`, `1:1`, `3:2`).
- **Quick handoff.** Copy 144 DPI Retina PNG and TIFF data with `Command+C`, save directly to the Desktop with `Command+S`, drag the export chip straight into Slack or GitHub, pin any capture as an always-on-top translucent reference window with `Command+P`, or extract text locally with Apple Vision OCR.

## Example exports

![Cropmark exported output with Midnight Mesh backdrop and pixelated redaction](docs/assets/hero-editor-output.png)

![Cropmark exported output with Sonoma Sunset backdrop and Gaussian blur redaction](docs/assets/annotations-showcase.png)

## Requirements

- macOS 14.0 or later.
- Apple Swift 6 toolchain (Xcode Command Line Tools or Xcode).

## Build and run

Clone the repository and build the signed local app bundle without Xcode:

```bash
git clone https://github.com/AlexAmes123/cropmark.git
cd cropmark
./scripts/build-app.sh
```

`scripts/build-app.sh` compiles the release binary, generates `AppIcon.icns`, assembles `dist/Cropmark.app` with `Info.plist`, and ad-hoc signs the bundle so macOS Screen Recording permissions persist across launches.

Launch the app from the menu bar:

```bash
open dist/Cropmark.app
```

Open the interactive sample canvas right away to try every editing tool before granting Screen Recording permission:

```bash
dist/Cropmark.app/Contents/MacOS/Cropmark --demo
```

Open any local image file in the editor:

```bash
dist/Cropmark.app/Contents/MacOS/Cropmark --open /path/to/image.png
```

On the first live screen capture, macOS prompts for Screen Recording permission. Enable **Cropmark** in **System Settings**, **Privacy & Security**, **Screen Recording**, then reopen the app.

## Keyboard shortcuts

Global shortcuts work from any app without Accessibility permission.

| Shortcut | Scope | Action |
| --- | --- | --- |
| `Command+Shift+6` | Global | Capture area |
| `Command+Shift+7` | Global | Capture window |
| `Command+Shift+8` | Global | Open clipboard image in editor |
| `Space` (before drag) | Capture overlay | Toggle window snap mode |
| `Space` (hold while dragging) | Capture overlay | Reposition selection rectangle |
| `Shift` (hold while dragging) | Capture overlay | Lock 1:1 square selection |
| `C` | Capture overlay | Copy hex color under cursor |
| `Esc` | Capture overlay | Cancel capture |
| `V` `C` `A` `R` `O` `H` `P` `T` `N` `B` | Editor | Select tool |
| `Command+Z` / `Command+Shift+Z` | Editor | Undo and redo |
| `Command+C` | Editor | Copy rendered Retina image |
| `Command+S` / `Command+Shift+S` | Editor | Quick save to Desktop or export panel |
| `Command+D` | Editor | Duplicate selected annotation |
| `Command+P` | Editor | Pin rendered image to screen |
| `Command+0` / `Command+1` | Editor | Fit canvas or zoom to 100% |
| `Command+\` | Editor | Toggle right inspector panel |
| `Arrow` / `Shift+Arrow` | Editor | Nudge selected annotation by 1 px or 10 px |
| `Delete` | Editor | Delete selected annotation |

## Architecture

The package separates pure domain state and rendering from the macOS UI shell.

- `Sources/CropmarkCore` has zero AppKit or SwiftUI imports. It owns immutable `Sendable` document and geometry models, the `EditorReducer` and `HistoryStack`, the `CaptureSessionReducer` state machine, `CanvasViewport` math, `DocumentRenderer`, and `ImageExporter`.
- `Sources/CropmarkApp` is a thin AppKit and SwiftUI shell that binds `ScreenCaptureKit`, Carbon hotkeys, Apple Vision OCR, `NSPasteboard`, `CanvasNSView`, the toolbar, and the inspector onto `CropmarkCore`.
- `Tests/CropmarkCoreTests` runs 32 Swift Testing checks across 6 suites against `CropmarkCore`, including pixel-level assertions for image orientation, cropping, redaction mutation, backdrop geometry, and 144 DPI PNG and JPEG export.

Regenerate the source and test file list at the current commit:

```bash
find Sources Tests scripts -maxdepth 3 -type f | sort
```

## Verification

Run the Swift Testing suite:

```bash
./scripts/test.sh
```

Run the end-to-end render and PNG export smoke test on the built bundle:

```bash
dist/Cropmark.app/Contents/MacOS/Cropmark --smoke-test
```

Regenerate the PNG assets in `docs/assets/` directly from the built renderer:

```bash
dist/Cropmark.app/Contents/MacOS/Cropmark --render-showcase docs/assets
```

## License

MIT. See [LICENSE](LICENSE).
