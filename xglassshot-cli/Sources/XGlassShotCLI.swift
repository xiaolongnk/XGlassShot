import ArgumentParser
import Foundation

@available(macOS 10.15, macCatalyst 13, iOS 13, tvOS 13, watchOS 6, *)
struct XGlassShotCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "lumicat",
        abstract: "LumiCat CLI v3.2 — studio-grade single-window ScreenCaptureKit recording, Studio Stage backdrops, beautify-video, and OCR for humans and AI agents.",
        version: "3.2.1",
        subcommands: [
            CapabilitiesCommand.self,
            ScreensCommand.self,
            WindowsCommand.self,
            ScreenshotCommand.self,
            RecordCommand.self,
            BeautifyCommand.self,
            BeautifyVideoCommand.self,
            OCRCommand.self,
            RecordDaemon.self  // hidden; invoked by `record start` internally
        ]
    )
}
