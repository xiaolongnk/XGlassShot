import ArgumentParser
import Foundation

struct CapabilitiesCommand: ParsableCommand {
    static let configuration = CommandConfiguration(commandName: "capabilities", abstract: "Describe the JSON automation interface without requesting capture permission.")

    func run() {
        JSONOutput.success(Self.makeResponse())
    }

    static func makeResponse() -> CapabilityResponse {
        CapabilityResponse(
            schema_version: 1,
            commands: [
                CapabilityCommand(name: "screens", options: [], result: ["screens: index, name, width, height, primary"]),
                CapabilityCommand(name: "windows", options: [], result: ["windows: window_id, app, title, x, y, width, height, pid"]),
                CapabilityCommand(
                    name: "screenshot",
                    options: ["--screen", "--region", "--app", "--window-id", "--padding", "--backdrop", "--quality", "--output", "--directory", "--prefix"],
                    result: ["path", "width", "height"]
                ),
                CapabilityCommand(
                    name: "record",
                    options: ["--app", "--window-id", "--screen", "--region", "--padding", "--quality", "--duration", "--no-cursor", "--audio", "--mic", "--raw-mic", "--fps", "--backdrop", "--backdrop-image", "--backdrop-blur", "--aspect", "--preset", "--output", "--out", "--directory", "--prefix"],
                    result: ["status", "output", "path", "duration_s", "width", "height", "fps", "bytes", "frames", "backdrop", "aspect", "preset", "cursor", "audio", "mic", "mic_noise_suppression", "quality", "backdrop_image", "backdrop_blur"]
                ),
                CapabilityCommand(
                    name: "record start",
                    options: ["--screen", "--region", "--app", "--window-id", "--padding", "--quality", "--no-cursor", "--audio", "--mic", "--raw-mic", "--fps", "--output", "--directory", "--prefix"],
                    result: ["status", "output"]
                ),
                CapabilityCommand(name: "record stop", options: [], result: ["path", "duration_s"]),
                CapabilityCommand(
                    name: "beautify",
                    options: ["--backdrop", "--padding", "--quality", "--output"],
                    result: ["path", "width", "height", "quality", "backdrop", "padding"]
                ),
                CapabilityCommand(
                    name: "beautify-video",
                    options: ["--backdrop", "--aspect", "--trim-start", "--trim-end", "--preset", "--output"],
                    result: ["path", "output", "width", "height", "duration_s", "frame_count", "bytes", "backdrop", "aspect", "preset"]
                ),
                CapabilityCommand(name: "ocr", options: [], result: ["path", "text", "lines"])
            ],
            notes: [
                "List screens before selecting an index; regions use display-local top-left points.",
                "Recording quality is `4k` (default: true 2x Retina physical pixels capped at 3840×2160, H.264 High Profile 24–35 Mbps) or `1080p` (capped at 1920×1080, 12–16 Mbps). Screenshot/beautify also accept `low`/`high`/`4k`.",
                "`windows` lists on-screen normal app windows (layer 0, non-empty bounds) as JSON.",
                "Use --app <name> (case-insensitive substring on owner name, largest/frontmost match) or --window-id <id> for pixel-exact window capture and recording.",
                "Use --padding <pt> on screenshot/record start/beautify to expand the capture/composite margin so no window edge or shadow is clipped.",
                "Backdrop presets: peach, aurora, ocean, midnight, slate; or pass a local wallpaper image path to --backdrop.",
                "Screenshot/beautify with --backdrop composites the window centered with a soft studio shadow, rounded frame and breathing padding.",
                "`record` (foreground) supports --duration, --no-cursor, --audio (system audio), --mic (microphone mixed with system audio into AAC 48 kHz stereo 192 kbps), --fps (default 60), --quality 4k|1080p (default 4k), and optional --backdrop/--aspect/--preset to beautify the capture in one step.",
                "LumiCat v2.2 single-window recording uses ScreenCaptureKit SCContentFilter(desktopIndependentWindow:) so overlapping windows and desktop clutter never leak and the desktop is not hijacked. --app matches app name or bundle ID's largest visible window; --window-id selects an exact window; --no-cursor sets showsCursor=false.",
                "Studio Stage backdrops for record (12 curated presets): clean, aurora, peach, obsidian, ocean, midnight, slate, sunset, sage, lavender, cream, mesh-indigo (aliases mesh_indigo, meshindigo), or none for the raw window capture. --aspect accepts auto, 16:9, or 9:16; --out is an alias for --output. The window is centered with rounded corners, a subtle Apple studio shadow and balanced padding at true 2x Retina 60fps.",
                "Custom image wallpaper for record: pass --backdrop-image <path> (PNG/JPEG/HEIC/WebP) to override preset backdrops (even when --backdrop is omitted), with optional --backdrop-blur <0..40> (default 0; edge-clamped Gaussian blur). The image is aspect-filled (cover) centered behind the rounded window frame, shadow and hairline rim. Missing or unreadable images fail closed with a clear error and exit 1.",
                "Use --region x,y,w,h to record any custom screen region (for example two apps side by side) at true 2x Retina quality with audio.",
                "Microphone capture (--mic) enables Apple native voice processing (AI ambient noise suppression + acoustic echo cancellation) plus an 80 Hz high-pass fan-rumble filter and soft speech-floor noise gate by default; pass --raw-mic to opt out. System audio is always kept clean and unprocessed.",
                "`beautify-video <input>` composites video onto a studio backdrop with rounded corners, soft shadow, balanced padding, --aspect original|16:9|9:16, --trim-start/--trim-end, and --preset master|social|gif. Social MP4 targets under 3 MB; GIF samples at 15fps.",
                "`ocr <image>` uses Apple Vision accurate recognition with zh-Hans and en-US language correction, returning path, text and lines.",
                "Use --output for an exact path, or --directory and --prefix for unique automatic names.",
                "Directories are created as needed; automatic prefixes omit /, :, NUL and newlines and are limited to 60 characters.",
                "Capture runtime failures return JSON {error: string} and exit 1. Parser syntax errors use stderr.",
                "Screenshots never overwrite existing files. GUI directory grants and preferences are separate; provide explicit CLI destinations.",
                "Screen capture requires terminal permission in macOS; capabilities and help do not."
            ]
        )
    }

    static func jsonString() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(makeResponse()),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

struct CapabilityResponse: Encodable {
    let schema_version: Int
    let commands: [CapabilityCommand]
    let notes: [String]
}

struct CapabilityCommand: Encodable {
    let name: String
    let options: [String]
    let result: [String]
}
