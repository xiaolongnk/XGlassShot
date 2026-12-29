import ArgumentParser
import Foundation

struct WindowsCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "windows",
        abstract: "List on-screen normal app windows as JSON."
    )

    func run() {
        let windows = WindowService.listWindows()
        guard let data = try? JSONEncoder().encode(windows),
              let text = String(data: data, encoding: .utf8) else {
            JSONOutput.failure("Failed to encode window list.")
        }
        print(text)
    }
}
