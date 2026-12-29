import ArgumentParser
import Foundation

@available(macOS 10.15, macCatalyst 13, iOS 13, tvOS 13, watchOS 6, *)
struct XGlassShotCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "xglassshot",
        abstract: "XGlassShot CLI — screenshot and screen recording for AI agents.",
        version: "2.0.0",
        subcommands: [
            CapabilitiesCommand.self,
            ScreensCommand.self,
            WindowsCommand.self,
            ScreenshotCommand.self,
            RecordCommand.self,
            BeautifyCommand.self,
            OCRCommand.self,
            RecordDaemon.self  // hidden; invoked by `record start` internally
        ]
    )
}
