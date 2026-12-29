import ArgumentParser
import Foundation

struct BeautifyVideoResponse: Encodable {
    let path: String
    let output: String
    let width: Int
    let height: Int
    let duration_s: Double
    let frame_count: Int
    let bytes: Int64
    let backdrop: String
    let aspect: String
    let preset: String
}

struct BeautifyVideoCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "beautify-video",
        abstract: "Composite a recorded video onto a studio backdrop with rounded corners, shadow, aspect framing, trim, and MP4/GIF export."
    )

    @Argument(help: "Input video path (MOV/MP4/M4V).")
    var input: String

    @Option(name: .long, help: "Backdrop preset: peach, aurora, ocean, midnight, slate. Defaults to aurora.")
    var backdrop: String = "aurora"

    @Option(name: .long, help: "Output aspect ratio: original, 16:9, or 9:16. Defaults to original.")
    var aspect: String = "original"

    @Option(name: .long, help: "Trim start time in seconds. Defaults to 0.")
    var trimStart: Double?

    @Option(name: .long, help: "Trim end time in seconds. Defaults to the end of the video.")
    var trimEnd: Double?

    @Option(name: .long, help: "Export preset: master (high-bitrate H.264 MP4), social (< 3 MB MP4), or gif. Defaults to master.")
    var preset: String = "master"

    @Option(name: .long, help: "Output path. Defaults to <input>-beautified.<mp4|gif>.")
    var output: String?

    func run() async throws {
        do { try await execute() }
        catch { JSONOutput.failure(error.localizedDescription) }
    }

    private func execute() async throws {
        guard let parsedBackdrop = VideoBackdrop(cliValue: backdrop) else {
            let names = VideoBackdrop.allCases.map(\.rawValue).joined(separator: ", ")
            JSONOutput.failure("Invalid --backdrop '\(backdrop)'. Use one of: \(names).")
        }
        guard let parsedAspect = VideoAspect(cliValue: aspect) else {
            JSONOutput.failure("Invalid --aspect. Expected original, 16:9, or 9:16.")
        }
        guard let parsedPreset = VideoExportPreset(cliValue: preset) else {
            JSONOutput.failure("Invalid --preset. Expected master, social, or gif.")
        }
        if let trimStart, !trimStart.isFinite {
            JSONOutput.failure("Invalid --trim-start. Expected a number of seconds.")
        }
        if let trimEnd, !trimEnd.isFinite {
            JSONOutput.failure("Invalid --trim-end. Expected a number of seconds.")
        }
        let expandedInput = (input as NSString).expandingTildeInPath
        let inputURL = URL(fileURLWithPath: expandedInput)
        guard FileManager.default.fileExists(atPath: inputURL.path) else {
            JSONOutput.failure("Input video does not exist: \(expandedInput)")
        }

        let outputURL: URL
        if let output {
            outputURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)
        } else {
            let base = (expandedInput as NSString).deletingPathExtension
            outputURL = URL(fileURLWithPath: "\(base)-beautified.\(parsedPreset.preferredExtension)")
        }

        let options = VideoBeautifyOptions(
            backdrop: parsedBackdrop,
            aspect: parsedAspect,
            preset: parsedPreset,
            trimStart: trimStart,
            trimEnd: trimEnd
        )
        let result = try await VideoBeautifyExporter.export(input: inputURL, output: outputURL, options: options)
        JSONOutput.success(BeautifyVideoResponse(
            path: result.url.path,
            output: result.url.path,
            width: result.width,
            height: result.height,
            duration_s: result.duration,
            frame_count: result.frameCount,
            bytes: result.byteSize,
            backdrop: result.backdrop.rawValue,
            aspect: result.aspect.rawValue,
            preset: result.preset.rawValue
        ))
    }
}
