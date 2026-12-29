import ArgumentParser
import AppKit
import ScreenCaptureKit
import CoreGraphics

@available(macOS 10.15, macCatalyst 13, iOS 13, tvOS 13, watchOS 6, *)
struct ScreenshotCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "screenshot",
        abstract: "Capture a screenshot and save it to disk."
    )

    @Option(name: .long, help: "Screen index (from `xglassshot screens`). Defaults to primary screen.")
    var screen: Int = 0

    @Option(name: .long, help: "Capture region as x,y,w,h in integer points (top-left origin). Defaults to full screen.")
    var region: String?

    @Option(name: .long, help: "Match a visible normal app window by case-insensitive owner name substring (e.g. HappyDiary) for pixel-exact capture.")
    var app: String?

    @Option(name: .long, help: "Capture an exact visible window by its window_id (see `xglassshot windows`).")
    var windowId: Int?

    @Option(name: .long, help: "Breathing padding in points around the captured window/composite so no edge or shadow is clipped. Defaults to 0.")
    var padding: Int = 0

    @Option(name: .long, help: "Curated backdrop preset (peach, aurora, ocean, midnight, slate) or a local image path. Composites the window over the backdrop.")
    var backdrop: String?

    @Option(name: .long, help: "Image quality: low (1x), high (2x), or 4k (3840px long edge). Defaults to high.")
    var quality: String = "high"

    @Option(name: .long, help: "Output file path. Defaults to ~/Pictures/XGlassShot/xglassshot-<timestamp>.png.")
    var output: String?

    @Option(name: .long, help: "Destination directory for a unique automatic filename. Cannot be combined with --output.")
    var directory: String?

    @Option(name: .long, help: "Automatic filename prefix; default: xglassshot. Cannot be combined with --output.")
    var prefix: String?

    func run() async throws {
        do { try await capture() }
        catch { JSONOutput.failure(error.localizedDescription) }
    }

    private func capture() async throws {
        guard let parsedQuality = PixelQuality(cliValue: quality) else {
            JSONOutput.failure("Invalid --quality. Expected low, high, or 4k.")
        }
        guard padding >= 0 else {
            JSONOutput.failure("Invalid --padding. Expected a non-negative integer in points.")
        }
        if app != nil && windowId != nil {
            JSONOutput.failure("Use either --app or --window-id, not both.")
        }
        if output != nil && (directory != nil || prefix != nil) { throw CaptureDestination.DestinationError.conflictingOptions }

        let usesWindowSelector = app != nil || windowId != nil
        if usesWindowSelector && region != nil {
            JSONOutput.failure("Do not combine --app/--window-id with --region.")
        }
        if !usesWindowSelector && padding > 0 && backdrop == nil {
            JSONOutput.failure("--padding requires --app/--window-id or --backdrop.")
        }

        // Resolve the window before requesting capture permission so a bad name
        // yields a clean JSON error deterministically.
        var targetWindow: WindowRecord?
        if usesWindowSelector {
            do {
                targetWindow = try WindowService.resolve(app: app, windowID: windowId)
            } catch {
                JSONOutput.failure(error.localizedDescription)
            }
        }

        PermissionCheck.requireScreenRecording()
        let outputURL = try CaptureDestination.resolve(output: output, directory: directory, prefix: prefix)

        if let targetWindow {
            let finalImage = try await captureWindow(targetWindow, quality: parsedQuality)
            try ImageFile.writePNG(finalImage, to: outputURL, overwrite: false)
            JSONOutput.success(ScreenshotResponse(
                path: outputURL.path,
                width: finalImage.width,
                height: finalImage.height
            ))
        }

        let nsScreens = NSScreen.screens
        guard !nsScreens.isEmpty else {
            JSONOutput.failure("No screens found.")
        }
        guard screen >= 0 && screen < nsScreens.count else {
            JSONOutput.failure("Screen index \(screen) is out of range. Use `xglassshot screens` to list available screens.")
        }
        let nsScreen = nsScreens[screen]
        let captureRegion = try CaptureRegion.parse(region, size: nsScreen.frame.size)

        let compositing = backdrop != nil
        let captureScale: CGFloat
        if compositing && parsedQuality == .ultra4k {
            let usable = max(1, BeautifyLayout.target4KLongEdge - 4 * CGFloat(padding))
            captureScale = usable / max(1, max(captureRegion.width, captureRegion.height))
        } else if compositing {
            captureScale = 2.0
        } else {
            captureScale = parsedQuality.directCaptureScale(for: captureRegion.size)
        }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let targetDisplay = findDisplay(for: nsScreen, in: content.displays) else {
            JSONOutput.failure("Could not find a matching SCDisplay for screen \(screen).")
        }

        let displayRegion = convertToDisplayCoordinates(captureRegion, screen: nsScreen, display: targetDisplay)
        let captureWidth = max(1, Int(ceil(captureRegion.width * captureScale)))
        let captureHeight = max(1, Int(ceil(captureRegion.height * captureScale)))

        let filter = SCContentFilter(display: targetDisplay, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = displayRegion
        config.width = captureWidth
        config.height = captureHeight
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = true

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

        var finalImage = image
        if let backdrop {
            let backdropImage = try renderBackdrop(backdrop, windowPixelSize: CGSize(width: image.width, height: image.height),
                                                   quality: parsedQuality)
            guard let composed = ImageCompositor.compose(window: image, backdrop: backdropImage,
                                                         padding: CGFloat(padding), quality: parsedQuality) else {
                JSONOutput.failure("Failed to composite screenshot over backdrop.")
            }
            finalImage = composed
        }

        try ImageFile.writePNG(finalImage, to: outputURL, overwrite: false)

        JSONOutput.success(ScreenshotResponse(
            path: outputURL.path,
            width: finalImage.width,
            height: finalImage.height
        ))
    }

    // MARK: - Window capture

    private func captureWindow(_ window: WindowRecord, quality: PixelQuality) async throws -> CGImage {
        // Window capture tops out at the native 2x Retina backing resolution;
        // requesting a larger pixel size makes ScreenCaptureKit pad the rest
        // with black. Capture at native 2x, then let the compositor handle
        // low downsampling or 4K high-quality upscaling.
        let captured = try await WindowService.captureWindow(window, scale: 2.0)

        var backdropImage: CGImage?
        if let backdrop {
            backdropImage = try renderBackdrop(backdrop,
                                               windowPixelSize: CGSize(width: captured.width, height: captured.height),
                                               quality: quality)
        }
        guard let composed = ImageCompositor.compose(window: captured, backdrop: backdropImage,
                                                     padding: CGFloat(padding), quality: quality) else {
            JSONOutput.failure("Failed to composite window image.")
        }
        return composed
    }

    private func renderBackdrop(_ spec: String, windowPixelSize: CGSize, quality: PixelQuality) throws -> CGImage {
        let plan = BeautifyLayout.plan(pixelSize: windowPixelSize, padding: CGFloat(padding), quality: quality)
        return try BackdropRenderer.render(spec: spec, size: plan.outputSize)
    }

    // MARK: - Helpers

    private func findDisplay(for screen: NSScreen, in displays: [SCDisplay]) -> SCDisplay? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let id = num.uint32Value
        return displays.first(where: { $0.displayID == id })
    }

    private func convertToDisplayCoordinates(_ region: CGRect, screen: NSScreen, display: SCDisplay) -> CGRect {
        let displayBounds = CGRect(origin: .zero, size: display.frame.size)
        guard region.origin.x.isFinite, region.origin.y.isFinite,
              region.width >= 1, region.height >= 1, displayBounds.contains(region) else {
            JSONOutput.failure("Capture region is outside the selected display. No capture was made.")
        }
        return region
    }
}
