import AppKit
import Foundation
import ServiceManagement
import SwiftUI
import Combine

@MainActor
final class LaunchManager: ObservableObject {
    static let shared = LaunchManager()

    @Published private(set) var isAutoStartEnabled: Bool = false

    private let mainAppService = SMAppService.mainApp
    private var activeObserver: NSObjectProtocol?

    private init() {
        checkStatus()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkStatus()
            }
        }
    }

    func checkStatus() {
        isAutoStartEnabled = (mainAppService.status == .enabled)
    }

    func register() {
        do {
            try mainAppService.register()
        } catch {
            NSLog("LumiCat: failed to register auto start: %@", error.localizedDescription)
        }
        checkStatus()
    }

    func unregister() {
        do {
            try mainAppService.unregister()
        } catch {
            NSLog("LumiCat: failed to unregister auto start: %@", error.localizedDescription)
        }
        checkStatus()
    }
}
