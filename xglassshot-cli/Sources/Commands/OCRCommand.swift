import ArgumentParser
import Foundation
import Vision

struct OCRResponse: Encodable {
    let path: String
    let text: String
    let lines: [String]
}

struct OCRCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ocr",
        abstract: "Extract text from an image using Apple Vision."
    )

    @Argument(help: "Input image path.")
    var input: String

    func run() {
        do { try execute() }
        catch { JSONOutput.failure(error.localizedDescription) }
    }

    private func execute() throws {
        let expanded = (input as NSString).expandingTildeInPath
        let image = try ImageFile.load(expanded)

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        let observations = (request.results ?? []).compactMap { observation -> (box: CGRect, text: String)? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let trimmed = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return (observation.boundingBox, trimmed)
        }.sorted { lhs, rhs in
            // Vision bounding boxes use bottom-left origin: higher maxY reads first.
            if abs(lhs.box.maxY - rhs.box.maxY) > 0.015 {
                return lhs.box.maxY > rhs.box.maxY
            }
            return lhs.box.minX < rhs.box.minX
        }

        let lines = observations.map(\.text)
        JSONOutput.success(OCRResponse(path: expanded, text: lines.joined(separator: "\n"), lines: lines))
    }
}
