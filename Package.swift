// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "XGlassShotReliability",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../../code/ontide-license-kit")
    ],
    targets: [
        .target(
            name: "CaptureCore",
            dependencies: [
                .product(name: "OntideLicenseKit", package: "ontide-license-kit")
            ],
            path: "XGlassShot",
            exclude: ["PrivacyInfo.xcprivacy", "ThirdPartyNotices.txt", "AppAppearance.swift", "TextClipboardRailView.swift", "GlassCapOnboardingView.swift", "GlassControls.swift", "GlassSurface.swift", "GlassTheme.swift", "TopBarView.swift", "Assets.xcassets", "BeautifulExportView.swift", "CaptureImageSupport.swift", "CapturePreviewView.swift", "Color+Hex.swift", "CompactWindowSizing.swift", "ContentView.swift", "DisplayIdentity.swift", "DockToggle.swift", "XGlassShotApp.swift", "GIFExportView.swift", "GlassView.swift", "HeroActionButton.swift", "Info.plist", "LanguageSwitcher.swift", "LaunchManager.swift", "Localizable.json", "LocalizationManager.swift", "OverlayManager.swift", "PermissionManager.swift", "PlaybackControlsGuard.swift", "ScreenRecorder.swift", "SelectionOverlay.swift", "SelectionOverlayDecorations.swift", "SettingsDock.swift", "ShortcutsManager.swift", "KeyboardShortcutsView.swift", "StatusBarManager.swift", "StorageManager.swift", "Theme.swift", "VisualEffectBackground.swift", "VideoStudioView.swift", "RecordingBarView.swift"],
            sources: ["RecordingSpec.swift", "StereoAudioMixer.swift", "MicrophoneCaptureEngine.swift", "BackdropOpacity.swift", "CaptureHistory.swift", "ClipboardRegister.swift", "GlassCapPreferences.swift", "ShortcutConflictDetector.swift", "ShortcutDefinitions.swift", "ClipboardHistoryStore.swift", "CaptureSession.swift", "CaptureGeometry.swift", "CaptureAnnotation.swift", "CaptureFileStore.swift", "RecordingWriter.swift", "LegacySettings.swift", "CaptureThumbnail.swift", "BackgroundImageStore.swift", "OCRManager.swift", "BeautifulExportCompositor.swift", "GIFExporter.swift", "VideoBeautifyExporter.swift", "LumiCatLicense.swift"]
        ),
        .testTarget(name: "CaptureCoreTests", dependencies: ["CaptureCore", .product(name: "OntideLicenseKit", package: "ontide-license-kit")], path: "Tests")
    ]
)
