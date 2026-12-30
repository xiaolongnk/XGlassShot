# xglassshot-cli

A standalone Swift command-line tool that exposes XGlassShot's screenshot and screen recording functionality to AI agents via a JSON CLI interface.

## Requirements

- macOS 14.0+
- Screen Recording permission granted to the terminal in System Settings > Privacy & Security > Screen Recording

## Installation

```bash
cd xglassshot-cli
chmod +x install.sh
./install.sh
```

This builds a release binary and installs it into `~/.local/bin/xglassshot`. Add `~/.local/bin` to PATH if needed. An optional first argument to `install.sh` selects a different install directory.

## Usage

### Discover the interface

```bash
xglassshot capabilities
```

This returns schema version 1, supported commands/options, JSON result fields, coordinate rules, and permission requirements. It does not request capture permission. The GUI keeps its own sandbox directory grants; pass explicit CLI destinations to keep agent runs predictable.

### List screens

```bash
xglassshot screens
```

```json
{
  "screens": [
    {"index": 0, "name": "Built-in Retina Display", "width": 2560, "height": 1600, "primary": true}
  ]
}
```

### List windows

```bash
xglassshot windows
```

Returns on-screen normal app windows (layer 0, non-empty bounds) as a JSON array:
`[{window_id, app, title, x, y, width, height, pid}]`.

### Take a screenshot

```bash
# Full primary screen, default output path
xglassshot screenshot

# Specific screen, specific region
xglassshot screenshot --screen 1 --region 0,0,1280,800

# Pixel-exact app window capture (case-insensitive owner-name match)
xglassshot screenshot --app HappyDiary --output /tmp/happydiary.png

# Exact window + padded region or curated backdrop composition
xglassshot screenshot --app HappyDiary --backdrop aurora --padding 96 --quality 4k --output /tmp/hero.png

# A directory and prefix, including spaces and Unicode
xglassshot screenshot --screen 1 --directory "$HOME/Pictures/项目 A" --prefix "design review"

# Custom path, low quality (1x scale)
xglassshot screenshot --quality low --output /tmp/cap.png
```

`--app` matches the window owner name case-insensitively and picks the largest/frontmost visible window; `--window-id` selects an exact window from `xglassshot windows`. `--padding <pt>` expands the capture/composite margin so window edges and shadows are never clipped.

`--backdrop` accepts `peach`, `aurora`, `ocean`, `midnight`, `slate` or a local wallpaper image path. The window is composited centered with a soft studio drop shadow, rounded frame and breathing padding.

`--quality` supports `low` (1x compact), `high` (2x native Retina) and `4k` (3840px long-edge studio canvas).

### Beautify an existing image

```bash
xglassshot beautify input.png --backdrop aurora --padding 96 --quality 4k --output styled.png
```

### OCR an image (Apple Vision)

```bash
xglassshot ocr styled.png
```

Returns `{path, text, lines}` using accurate Vision recognition with `zh-Hans` and `en-US` language correction.

```json
{"height": 1600, "path": "/Users/you/Pictures/XGlassShot/xglassshot_20261017-143201-000-A1B2C3D4.png", "width": 2560}
```

### Record the screen

```bash
# Start recording (launches a background daemon)
xglassshot record start
xglassshot record start --screen 0 --region 0,0,1280,800 --quality high --directory /tmp/review --prefix agent
xglassshot record start --app HappyDiary --window-id 106843 --padding 48 --quality high --output /tmp/demo.mov

# Stop recording (signals daemon, waits for file to finalise)
xglassshot record stop
```

`record start` accepts `--app`, `--window-id` and `--padding` like `screenshot`.

Start response:
```json
{"output": "/Users/you/Movies/XGlassShot/xglassshot_20261017-143201-000-A1B2C3D4.mov", "status": "recording"}
```

Stop response:
```json
{"duration_s": 12.4, "path": "/Users/you/Movies/XGlassShot/xglassshot_20261017-143201-000-A1B2C3D4.mov"}
```

### Studio recording & Beautify Video (CLI v3)

Direct foreground recording with cursor-free capture, system audio, 60fps default, and optional one-step beautify:

```bash
# 6s cursor-free 60fps 4K window recording with system audio + microphone, composited to a 16:9 aurora studio MP4
lumicat record --app HappyDiary --duration 6 --no-cursor --audio --mic --fps 60 --quality 4k \
  --backdrop aurora --aspect 16:9 --preset master --output /tmp/demo.mp4

# Two apps side by side: record a 1440x900pt custom region at true 2x Retina 2880x1800 with mic + system audio
lumicat record --region 0,120,1440,900 --quality 4k --audio --mic --no-cursor --duration 15 --output /tmp/dual-app.mp4

# 1080p Full HD (12–16 Mbps H.264 High Profile)
lumicat record --app ReadOwl --quality 1080p --mic --no-cursor --duration 8 --output /tmp/readowl-1080p.mp4

# Compact < 3 MB social export (bitrate auto-computed from duration)
lumicat record --window-id 106843 --duration 12 --no-cursor \
  --backdrop midnight --aspect 9:16 --preset social --output /tmp/social.mp4

# Raw recording until SIGINT/SIGTERM (no --duration)
lumicat record --app ReadOwl --no-cursor --audio --fps 60 --output /tmp/raw.mov
```

`--quality 4k` (default) captures at true 2x Retina physical pixels capped cleanly at 3840×2160 with H.264 High Profile at 24–35 Mbps; `--quality 1080p` caps at 1920×1080 with 12–16 Mbps. `--mic` enables microphone capture on macOS 15+ and mixes it with system audio into a single AAC 48 kHz stereo 192 kbps track; if the microphone is unavailable, system audio keeps recording gracefully. `--region x,y,w,h` records any custom screen region (e.g. two apps side by side) at true Retina 4K with audio.

`--mic` enables Apple-native microphone noise suppression by default: AVAudioEngine voice processing (`AVAudioInputNode.setVoiceProcessingEnabled(true)` — FaceTime-class AI ambient noise suppression + acoustic echo cancellation), plus a pure-Swift 80 Hz biquad high-pass filter (removes Mac fan rumble / AC hum) and a gentle speech-floor noise gate applied strictly to the microphone channel before mixing. System audio is never processed and stays bit-clean. Pass `--raw-mic` to opt out and record raw microphone audio.

`record start` / `record stop` also accept `--no-cursor`, `--audio`, `--mic`, `--raw-mic`, `--fps` and `--quality 4k|1080p`.

### v2.2 Single-Window Studio Stage (native ScreenCaptureKit)

`lumicat record --app <nameOrBundleID>` and `--window-id <CGWindowID>` capture exactly one window with `SCContentFilter(desktopIndependentWindow:)`: overlapping windows and desktop clutter never leak, the desktop is not hijacked, and `--no-cursor` sets `SCStreamConfiguration.showsCursor = false`. Frames are written on a constant 60fps grid at true 2x Retina (H.264 High Profile, 4K 24–35 Mbps), `--duration` auto-stops, and faststart MP4 finalization cleans up staging sidecars.

```bash
# 3s cursor-free Studio Stage recording of QuietFox at 60fps (clean backdrop, auto aspect)
lumicat record --app QuietFox --backdrop clean --no-cursor --fps 60 --duration 3 --out /tmp/proof.mp4

# Exact window id + dark obsidian stage in 9:16
lumicat record --window-id 106843 --backdrop obsidian --aspect 9:16 --no-cursor --duration 8 --output /tmp/obsidian.mp4

# Raw single-window capture with no backdrop
lumicat record --app LumaBar --backdrop none --no-cursor --fps 60 --duration 4 --out /tmp/raw-window.mov
```

Studio Stage backdrops: `clean`, `aurora`, `peach`, `obsidian` (legacy `ocean`, `midnight`, `slate` also accepted) or `none`. The captured window frame is centered over the stage with rounded corners, a subtle Apple studio drop shadow and balanced padding via the AVFoundation frame compositor. `--aspect` accepts `auto` (default, keeps the window's native pixel size), `16:9`, or `9:16`; `--out` is an alias for `--output`.

Beautify an existing video (trim, studio backdrop, rounded corners, shadow, aspect framing, MP4/GIF):

```bash
lumicat beautify-video input.mov --backdrop peach --aspect 16:9 \
  --trim-start 0.8 --trim-end 12.4 --preset master --output master.mp4

lumicat beautify-video input.mov --backdrop ocean --aspect 9:16 \
  --trim-start 1.0 --trim-end 8.0 --preset social --output social.mp4   # < 3 MB

lumicat beautify-video input.mov --backdrop slate --aspect original \
  --trim-start 0 --trim-end 5 --preset gif --output crisp.gif          # 15fps GIF
```

Presets: `master` (high-bitrate H.264 MP4 with faststart), `social` (auto bitrate kept comfortably under 3 MB), `gif` (native ImageIO 15fps GIF). Backdrops: `clean`, `aurora`, `peach`, `obsidian`, plus legacy `ocean`, `midnight`, `slate`. Aspects: `auto`/`original`, `16:9` (1920×1080 / 1280×720), `9:16` (1080×1920 / 720×1280). Everything uses pure Apple frameworks (ScreenCaptureKit, AVFoundation, CoreGraphics, ImageIO) and is App Sandbox safe.

### Errors

Runtime capture failures exit with code 1 and print a JSON error object:

```json
{"error": "No screen recording permission. Grant permission to your terminal in System Settings > Privacy & Security > Screen Recording."}
```

## Notes

- `--region` takes integer points with a top-left origin: `x,y,width,height`
- `--quality low` captures/composites at 1x scale; `--quality high` at 2x native Retina; `--quality 4k` targets a 3840px long-edge output canvas
- Recording state is persisted to `~/.glasscap-cli-state.json` (legacy path retained for compatibility); the background daemon exits automatically on `record stop`
- Default screenshot path: `~/Pictures/XGlassShot/xglassshot_<timestamp>-<id>.png`
- Default recording path: `~/Movies/XGlassShot/xglassshot_<timestamp>-<id>.mov`

### Safe screenshot automation

Screenshots refuse to overwrite an existing `--output` file. Automatic filenames include a random suffix. A missing display, zero-sized region, or region outside the selected display fails instead of capturing unexpected content. Use `--region=-10,0,100,100` when testing negative coordinates so the argument parser treats the value as a single argument.

Capture failures are returned as JSON with exit code 1. Invalid command-line syntax is reported by Swift ArgumentParser on stderr.

## Destination contract

- `--output` preserves the exact filename and requires its parent directory to exist. It cannot be combined with `--directory` or `--prefix`.
- `--directory` creates the directory tree as needed. Without it, automatic screenshots use `~/Pictures/XGlassShot` and recordings use `~/Movies/XGlassShot`.
- `--prefix` defaults to `xglassshot`; an empty prefix is supported. Automatic names use `<prefix>_yyyyMMdd-HHmmss-SSS-<random>.png` or `.mov`.
- Prefixes preserve Unicode and interior spaces, omit filename separators `/`, `:`, NUL and newlines, trim surrounding whitespace, and use at most 60 characters. These rules match the GUI's filename policy.
- Quality must be `low`, `high` or `4k`. Invalid regions, window selectors and screen indexes fail; recording inputs are checked before the background daemon starts.
- `record stop` waits for a stable, readable video with a video track and positive duration. If finalization fails, it reports an error and retains the output for inspection.

## Verification

```bash
swift test --package-path xglassshot-cli
ruby script/verify-agent-cli.rb /absolute/path/to/xglassshot /absolute/path/to/evidence-directory
```

Run the hardware script from the repository root with screen-capture permission already granted. It writes local test PNG/MOV files, exercises directories/prefixes with spaces and Chinese characters, checks overwrite protection and JSON failures, and records briefly on the second display when available. It never stops a pre-existing recording.
