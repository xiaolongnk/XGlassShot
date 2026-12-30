# XGlassShot automation

XGlassShot is a local macOS screenshot and recording tool. Use its JSON CLI when a task needs a screen capture; screen-content OCR and screenshot styling also exist in the GUI and stay local.

For SwiftUI or visual changes, start with [this app's Apple UI notes](docs/apple-ui-workflow.md), which contain the product's design and interaction requirements. If installed, the global `apple-desktop-ui` skill provides reusable Mac UI guidance; community skills remain optional technical review aids. Match API advice to Apple's current documentation and the actual project SDK. Verify active and inactive native windows; an inactive screenshot alone does not establish button color or contrast.

## Discover and capture

```bash
xglassshot capabilities
xglassshot screens
xglassshot windows
xglassshot screenshot --screen 1 --region 100,120,640,400 --quality high --directory "$PWD/captures" --prefix "agent-review"
xglassshot screenshot --app HappyDiary --backdrop aurora --padding 96 --quality 4k --output "$PWD/captures/hero.png"
xglassshot beautify input.png --backdrop peach --padding 96 --quality high --output styled.png
xglassshot ocr styled.png
```

- `capabilities` describes the versioned automation contract without prompting for capture permission.
- `windows` lists on-screen normal app windows (`window_id, app, title, x, y, width, height, pid`). `--app` performs case-insensitive owner-name matching; `--window-id` selects an exact window. `--padding <pt>` expands capture/composite margins.
- Curated backdrops: `peach`, `aurora`, `ocean`, `midnight`, `slate`, or a local wallpaper image path. `--quality` supports `low`, `high`, and `4k` (3840px long edge).
- `ocr` runs Apple Vision accurate recognition with `zh-Hans` and `en-US`.
- Relist screens before selecting an index. Regions are points with a top-left origin local to that screen; no fallback to a different monitor or full-screen capture occurs for invalid inputs.
- Use `--output` for an exact filename, or `--directory` and `--prefix` for automatic unique filenames. These forms cannot be combined. Automatic destination directories are created as needed. Screenshots refuse to overwrite existing files.
- GUI directory bookmarks and preferences belong to the sandboxed app. CLI callers should pass explicit destinations and prefixes; the CLI does not silently read or change GUI settings.
- Successful capture commands print JSON on stdout and exit 0; runtime capture failures print `{"error":"..."}` and exit 1. ArgumentParser syntax errors are on stderr. Always check the exit status before consuming `path`.
- Screen capture requires Screen Recording permission for the calling terminal. The CLI never opens a save panel. `capabilities` and `--help` do not require capture permission.
- `record start` supports the same destination flags. Pair it with `record stop`; stop validates playable media before returning success. Do not stop a recording you did not start.
- Single-window Studio Stage recording (v2.2): `xglassshot record --app QuietFox --backdrop clean --no-cursor --fps 60 --duration 3 --out proof.mp4`. `--app` matches app name or bundle ID's largest visible window via ScreenCaptureKit (`desktopIndependentWindow`); `--backdrop` accepts `clean|aurora|peach|obsidian|none`; `--aspect` accepts `auto|16:9|9:16`; `--out` aliases `--output`. GUI Settings > Capture exposes the matching "Clean Window + Studio Backdrop" toggle.

Build with `swift build --package-path xglassshot-cli -c release`. `bash xglassshot-cli/install.sh` installs into `~/.local/bin`; an optional directory argument changes that location. See [xglassshot-cli/README.md](xglassshot-cli/README.md) for response examples and hardware verification.
