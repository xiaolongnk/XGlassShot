import ArgumentParser
import CoreGraphics
import Foundation

struct BeautifyResponse: Encodable {
    let path: String
    let width: Int
    let height: Int
    let quality: String
    let backdrop: String
    let padding: Int
}

struct BeautifyCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "beautify",
        abstract: "Composite an image over a curated studio backdrop with padding and soft shadow."
    )

    @Argument(help: "Input image path (PNG/JPEG/etc).")
    var input: String

    @Option(name: .long, help: "Backdrop preset (peach, aurora, ocean, midnight, slate) or a local image path. Defaults to aurora.")
    var backdrop: String = "aurora"

    @Option(name: .long, help: "Breathing padding around the window in points. Defaults to 96.")
    var padding: Int = 96

    @Option(name: .long, help: "Output quality: low (1x), high (2x Retina), or 4k (long edge 3840). Defaults to high.")
    var quality: String = "high"

    @Option(name: .long, help: "Output PNG path. Defaults to <input>-beautified.png.")
    var output: String?

    func run() {
        do { try execute() }
        catch { JSONOutput.failure(error.localizedDescription) }
    }

    private func execute() throws {
        guard let parsedQuality = PixelQuality(cliValue: quality) else {
            JSONOutput.failure("Invalid --quality. Expected low, high, or 4k.")
        }
        guard padding >= 0 else {
            JSONOutput.failure("Invalid --padding. Expected a non-negative integer in points.")
        }

        let window = try ImageFile.load(input)
        let plan = BeautifyLayout.plan(pixelSize: CGSize(width: window.width, height: window.height),
                                       padding: CGFloat(padding), quality: parsedQuality)
        let backdropImage = try BackdropRenderer.render(spec: backdrop, size: plan.outputSize)
        guard let composed = ImageCompositor.compose(window: window, backdrop: backdropImage,
                                                     padding: CGFloat(padding), quality: parsedQuality) else {
            JSONOutput.failure("Failed to composite image over backdrop.")
        }

        let outputPath: String
        if let output {
            outputPath = (output as NSString).expandingTildeInPath
        } else {
            let expandedInput = (input as NSString).expandingTildeInPath
            outputPath = (expandedInput as NSString).deletingPathExtension + "-beautified.png"
        }
        let outputURL = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try ImageFile.writePNG(composed, to: outputURL, overwrite: true)

        JSONOutput.success(BeautifyResponse(
            path: outputURL.path,
            width: composed.width,
            height: composed.height,
            quality: parsedQuality.rawValue,
            backdrop: backdrop,
            padding: padding
        ))
    }
}
