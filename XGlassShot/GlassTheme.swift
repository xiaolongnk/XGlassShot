import SwiftUI
import AppKit

struct GlassShadowLayer {
    let color: Color
    let radius: CGFloat
    let y: CGFloat
}

/// Six signature Ontide luminous gradient palettes.
/// Five airy daylight gradients plus one calm dark studio (`warmInk`).
enum GlassTheme: String, CaseIterable, Identifiable {
    case morningPeach
    case mistBlue
    case sunsetGlow
    case emeraldDew
    case lavenderHaze
    case warmInk

    var id: String { rawValue }

    var isDark: Bool { self == .warmInk }

    /// Migrates legacy GlassCap 2.0 theme keys (`aurora`, `ocean`, `midnight`) cleanly.
    static func fromPersistedRawValue(_ raw: String?) -> GlassTheme {
        guard let raw, !raw.isEmpty else { return .morningPeach }
        if let exact = GlassTheme(rawValue: raw) { return exact }
        switch raw {
        case "aurora": return .morningPeach
        case "ocean": return .mistBlue
        case "midnight": return .warmInk
        default: return .morningPeach
        }
    }

    var title: String {
        switch self {
        case .morningPeach: return "Morning Peach".localized
        case .mistBlue: return "Mist Blue".localized
        case .sunsetGlow: return "Sunset Glow".localized
        case .emeraldDew: return "Emerald Dew".localized
        case .lavenderHaze: return "Lavender Haze".localized
        case .warmInk: return "Warm Ink".localized
        }
    }

    /// Exact primary hex pair matching the Ontide palette spec (Light Mode).
    var swatchHexes: (start: String, end: String) {
        switch self {
        case .morningPeach: return ("FFD8BE", "FFB5A7")
        case .mistBlue: return ("DCEEFB", "B6E0FE")
        case .sunsetGlow: return ("FFE5B4", "FF9E80")
        case .emeraldDew: return ("D8F3DC", "95D5B2")
        case .lavenderHaze: return ("EDE7F6", "D1C4E9")
        case .warmInk: return ("1C1E26", "2A2D3A")
        }
    }

    /// Rich jewel-toned swatch hex pair for the toolbar pill in Dark Mode.
    var darkSwatchHexes: (start: String, end: String) {
        switch self {
        case .morningPeach: return ("B56352", "7D3E33")
        case .mistBlue: return ("4D8AC4", "2C5785")
        case .sunsetGlow: return ("C47A4B", "854728")
        case .emeraldDew: return ("44946C", "285E44")
        case .lavenderHaze: return ("7E6BB5", "4E3E7D")
        case .warmInk: return ("3B4052", "1C1E26")
        }
    }

    /// Calm, low-glare dark studio stage gradient hex pair for Dark Mode.
    var darkStageHexes: (start: String, end: String) {
        switch self {
        case .morningPeach: return ("271C19", "36221D")
        case .mistBlue: return ("162130", "1D2E44")
        case .sunsetGlow: return ("2A1D16", "3A241A")
        case .emeraldDew: return ("15241D", "1C3227")
        case .lavenderHaze: return ("211C30", "2C2442")
        case .warmInk: return ("1C1E26", "2A2D3A")
        }
    }

    func swatchHexes(forDarkMode isDarkMode: Bool) -> (start: String, end: String) {
        isDarkMode ? darkSwatchHexes : swatchHexes
    }

    func stageHexes(forDarkMode isDarkMode: Bool) -> (start: String, end: String) {
        isDarkMode ? darkStageHexes : swatchHexes
    }

    var swatchGradient: LinearGradient {
        swatchGradient(forDarkMode: false)
    }

    func swatchGradient(forDarkMode isDarkMode: Bool) -> LinearGradient {
        let hexes = swatchHexes(forDarkMode: isDarkMode)
        return LinearGradient(
            colors: [Color(hex: hexes.start), Color(hex: hexes.end)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var matchingExportPreset: BeautifulExportCompositor.Options.GradientPreset {
        switch self {
        case .morningPeach: return .studioRose
        case .mistBlue: return .studioGlacier
        case .sunsetGlow: return .studioSequoia
        case .emeraldDew: return .studioEmerald
        case .lavenderHaze: return .studioOntide
        case .warmInk: return .studioSolar
        }
    }

    struct Blob {
        let center: CGPoint
        let size: CGSize
        let color: Color
        let alpha: Double
        let end: CGFloat
    }

    var pageBackground: Color {
        switch self {
        case .morningPeach: return Color(hex: "FFF6F0")
        case .mistBlue: return Color(hex: "F1F7FD")
        case .sunsetGlow: return Color(hex: "FFF5EC")
        case .emeraldDew: return Color(hex: "F0FAF3")
        case .lavenderHaze: return Color(hex: "F6F3FB")
        case .warmInk: return Color(hex: "1C1E26")
        }
    }

    var darkPageBackground: Color {
        switch self {
        case .morningPeach: return Color(hex: "1B1514")
        case .mistBlue: return Color(hex: "121821")
        case .sunsetGlow: return Color(hex: "1C1511")
        case .emeraldDew: return Color(hex: "111A15")
        case .lavenderHaze: return Color(hex: "171520")
        case .warmInk: return Color(hex: "1C1E26")
        }
    }

    func pageBackground(forDarkMode isDarkMode: Bool) -> Color {
        isDarkMode ? darkPageBackground : pageBackground
    }

    var baseColors: [Color] {
        [Color(hex: swatchHexes.start), Color(hex: swatchHexes.end)]
    }

    var gradientAngle: Double {
        isDark ? 145 : 135
    }

    var accentColor: Color {
        switch self {
        case .morningPeach: return Color(hex: "D96B52")
        case .mistBlue: return Color(hex: "2B7DC4")
        case .sunsetGlow: return Color(hex: "D96A3A")
        case .emeraldDew: return Color(hex: "2F8F63")
        case .lavenderHaze: return Color(hex: "7357B8")
        case .warmInk: return Color(hex: "8AB4F8")
        }
    }

    var darkAccentColor: Color {
        switch self {
        case .morningPeach: return Color(hex: "F29F85")
        case .mistBlue: return Color(hex: "7CC4FA")
        case .sunsetGlow: return Color(hex: "FFB088")
        case .emeraldDew: return Color(hex: "6EE7B7")
        case .lavenderHaze: return Color(hex: "C4B5FD")
        case .warmInk: return Color(hex: "8AB4F8")
        }
    }

    func accentColor(forDarkMode isDarkMode: Bool) -> Color {
        isDarkMode ? darkAccentColor : accentColor
    }

    var blobs: [Blob] {
        switch self {
        case .morningPeach:
            return [
                Blob(center: CGPoint(x: 0.16, y: 0.18), size: CGSize(width: 0.65, height: 0.60), color: Color(hex: "FFD8BE"), alpha: 0.72, end: 0.74),
                Blob(center: CGPoint(x: 0.84, y: 0.24), size: CGSize(width: 0.58, height: 0.58), color: Color(hex: "FFB5A7"), alpha: 0.64, end: 0.74),
                Blob(center: CGPoint(x: 0.72, y: 0.84), size: CGSize(width: 0.62, height: 0.58), color: Color(hex: "FFE5D9"), alpha: 0.70, end: 0.72),
                Blob(center: CGPoint(x: 0.20, y: 0.82), size: CGSize(width: 0.54, height: 0.54), color: Color(hex: "FCD5CE"), alpha: 0.58, end: 0.72)
            ]
        case .mistBlue:
            return [
                Blob(center: CGPoint(x: 0.15, y: 0.18), size: CGSize(width: 0.64, height: 0.60), color: Color(hex: "DCEEFB"), alpha: 0.76, end: 0.74),
                Blob(center: CGPoint(x: 0.85, y: 0.22), size: CGSize(width: 0.58, height: 0.60), color: Color(hex: "B6E0FE"), alpha: 0.66, end: 0.74),
                Blob(center: CGPoint(x: 0.76, y: 0.86), size: CGSize(width: 0.60, height: 0.58), color: Color(hex: "CFE8FF"), alpha: 0.64, end: 0.72),
                Blob(center: CGPoint(x: 0.20, y: 0.80), size: CGSize(width: 0.56, height: 0.54), color: Color(hex: "E0F2FE"), alpha: 0.60, end: 0.72)
            ]
        case .sunsetGlow:
            return [
                Blob(center: CGPoint(x: 0.16, y: 0.18), size: CGSize(width: 0.64, height: 0.60), color: Color(hex: "FFE5B4"), alpha: 0.74, end: 0.74),
                Blob(center: CGPoint(x: 0.84, y: 0.24), size: CGSize(width: 0.58, height: 0.58), color: Color(hex: "FF9E80"), alpha: 0.58, end: 0.74),
                Blob(center: CGPoint(x: 0.76, y: 0.84), size: CGSize(width: 0.62, height: 0.58), color: Color(hex: "FFC8A2"), alpha: 0.64, end: 0.72),
                Blob(center: CGPoint(x: 0.22, y: 0.82), size: CGSize(width: 0.54, height: 0.54), color: Color(hex: "FFE0B2"), alpha: 0.62, end: 0.72)
            ]
        case .emeraldDew:
            return [
                Blob(center: CGPoint(x: 0.16, y: 0.18), size: CGSize(width: 0.64, height: 0.60), color: Color(hex: "D8F3DC"), alpha: 0.74, end: 0.74),
                Blob(center: CGPoint(x: 0.84, y: 0.24), size: CGSize(width: 0.58, height: 0.58), color: Color(hex: "95D5B2"), alpha: 0.58, end: 0.74),
                Blob(center: CGPoint(x: 0.74, y: 0.84), size: CGSize(width: 0.60, height: 0.58), color: Color(hex: "B7E4C7"), alpha: 0.66, end: 0.72),
                Blob(center: CGPoint(x: 0.20, y: 0.82), size: CGSize(width: 0.54, height: 0.54), color: Color(hex: "E6F8EA"), alpha: 0.60, end: 0.72)
            ]
        case .lavenderHaze:
            return [
                Blob(center: CGPoint(x: 0.16, y: 0.18), size: CGSize(width: 0.64, height: 0.60), color: Color(hex: "EDE7F6"), alpha: 0.76, end: 0.74),
                Blob(center: CGPoint(x: 0.84, y: 0.24), size: CGSize(width: 0.58, height: 0.58), color: Color(hex: "D1C4E9"), alpha: 0.64, end: 0.74),
                Blob(center: CGPoint(x: 0.76, y: 0.84), size: CGSize(width: 0.60, height: 0.58), color: Color(hex: "E1D5F2"), alpha: 0.64, end: 0.72),
                Blob(center: CGPoint(x: 0.22, y: 0.82), size: CGSize(width: 0.54, height: 0.54), color: Color(hex: "F3EEFA"), alpha: 0.62, end: 0.72)
            ]
        case .warmInk:
            return [
                Blob(center: CGPoint(x: 0.18, y: 0.20), size: CGSize(width: 0.62, height: 0.58), color: Color(hex: "3B4258"), alpha: 0.52, end: 0.72),
                Blob(center: CGPoint(x: 0.82, y: 0.22), size: CGSize(width: 0.58, height: 0.58), color: Color(hex: "2A2D3A"), alpha: 0.62, end: 0.72),
                Blob(center: CGPoint(x: 0.76, y: 0.84), size: CGSize(width: 0.60, height: 0.58), color: Color(hex: "4A3B52"), alpha: 0.36, end: 0.72),
                Blob(center: CGPoint(x: 0.22, y: 0.82), size: CGSize(width: 0.54, height: 0.54), color: Color(hex: "2F3C4F"), alpha: 0.44, end: 0.72)
            ]
        }
    }

    var winTintBaseAlpha: Double {
        isDark ? 0.42 : 0.30
    }

    var winTintColor: Color {
        isDark ? Color(hex: "1C1E26") : .white
    }

    var winRim: Color {
        isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.90)
    }

    var winOuter: Color {
        isDark ? Color.black.opacity(0.65) : Color(hex: "0f172a").opacity(0.10)
    }

    var textPrimary: Color {
        isDark ? Color(hex: "F5F6FA") : Color(hex: "1C1E26")
    }

    var textSecondary: Color {
        isDark ? Color(hex: "F5F6FA").opacity(0.68) : Color(hex: "1C1E26").opacity(0.62)
    }

    var glass: Color {
        isDark ? Color.white.opacity(0.10) : Color.white.opacity(0.56)
    }

    var glassHi: Color {
        isDark ? Color.white.opacity(0.18) : Color.white.opacity(0.80)
    }

    var glassDock: Color {
        isDark ? Color(hex: "252834").opacity(0.62) : Color.white.opacity(0.64)
    }

    var glassBorder: Color {
        isDark ? Color.white.opacity(0.18) : Color.white.opacity(0.82)
    }

    var glassEdge: Color {
        isDark ? Color.white.opacity(0.10) : Color(hex: "1C1E26").opacity(0.08)
    }

    var glassSpecularTop: Color {
        isDark ? Color.white.opacity(0.24) : Color.white.opacity(0.96)
    }

    var glassSpecularBottom: Color {
        isDark ? Color.white.opacity(0.06) : Color.white.opacity(0.35)
    }

    var dockShadows: [GlassShadowLayer] {
        if isDark {
            return [GlassShadowLayer(color: .black.opacity(0.52), radius: 27, y: 22)]
        }
        return [
            GlassShadowLayer(color: accentColor.opacity(0.14), radius: 21, y: 18),
            GlassShadowLayer(color: Color(hex: "1C1E26").opacity(0.07), radius: 6, y: 4)
        ]
    }

    var capturePillShadow: GlassShadowLayer {
        GlassShadowLayer(color: Color(hex: "1C1E26").opacity(0.06), radius: 7, y: 4)
    }

    var filmstripShadow: GlassShadowLayer {
        GlassShadowLayer(color: Color(hex: "1C1E26").opacity(0.08), radius: 13, y: 10)
    }

    var primaryGradient: [Color] {
        isDark ? [Color(hex: "F5F6FA"), Color(hex: "D9DEE8")] : [Color(hex: "2A2D3A"), Color(hex: "1C1E26")]
    }

    var primaryForeground: Color {
        isDark ? Color(hex: "1C1E26") : .white
    }

    var primaryShadow: GlassShadowLayer {
        GlassShadowLayer(color: Color(hex: "1C1E26").opacity(0.22), radius: 8, y: 6)
    }

    var chip: Color {
        isDark ? Color.white.opacity(0.12) : Color.white.opacity(0.50)
    }

    var divider: Color {
        isDark ? Color.white.opacity(0.14) : Color(hex: "1C1E26").opacity(0.09)
    }

    var activeBackground: Color {
        accentColor.opacity(isDark ? 0.28 : 0.16)
    }

    var activeForeground: Color {
        accentColor
    }

    var nativeAppearance: NSAppearance.Name {
        isDark ? .darkAqua : .aqua
    }

    var placeholderGradients: [[Color]] {
        isDark
            ? [[Color(hex: "2A2D3A"), Color(hex: "1C1E26")], [Color(hex: "3B3752"), Color(hex: "1C1E26")], [Color(hex: "354152"), Color(hex: "1C1E26")]]
            : [[Color(hex: "FFD8BE"), Color(hex: "FFB5A7")], [Color(hex: "DCEEFB"), Color(hex: "B6E0FE")], [Color(hex: "EDE7F6"), Color(hex: "D1C4E9")]]
    }
}

/// Draws the luminous multi-layer Ontide mesh gradient with CoreGraphics via SwiftUI Canvas.
struct LuminousMeshView: View {
    let theme: GlassTheme

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let rect = CGRect(origin: .zero, size: size)
            let angle = theme.gradientAngle * .pi / 180
            let direction = CGVector(dx: sin(angle), dy: -cos(angle))
            let length = abs(size.width * direction.dx) + abs(size.height * direction.dy)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let start = CGPoint(x: center.x - direction.dx * length / 2,
                                y: center.y - direction.dy * length / 2)
            let end = CGPoint(x: center.x + direction.dx * length / 2,
                              y: center.y + direction.dy * length / 2)
            context.fill(Path(rect), with: .linearGradient(
                Gradient(colors: theme.baseColors), startPoint: start, endPoint: end))

            for blob in theme.blobs {
                let cx = blob.center.x * size.width
                let cy = blob.center.y * size.height
                let rx = blob.size.width * size.width
                let ry = blob.size.height * size.height
                guard rx > 0, ry > 0 else { continue }
                context.drawLayer { layer in
                    layer.translateBy(x: cx, y: cy)
                    layer.scaleBy(x: rx, y: ry)
                    let ellipse = Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2))
                    let gradient = Gradient(stops: [
                        .init(color: blob.color.opacity(blob.alpha), location: 0),
                        .init(color: blob.color.opacity(0), location: blob.end)
                    ])
                    layer.fill(ellipse, with: .radialGradient(
                        gradient, center: .zero, startRadius: 0, endRadius: 1))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Clean luminous studio stage canvas harmonized to the active Ontide theme.
/// Replaces the legacy checkerboard mosaic with a soft radial ambient tint and subtle hairline border.
struct OntideStageSurface: View {
    let theme: GlassTheme
    let isDark: Bool

    var body: some View {
        let stage = theme.stageHexes(forDarkMode: isDark)
        let accent = theme.accentColor(forDarkMode: isDark)
        ZStack {
            // Subtle luminous theme wash (calm deep studio wash in Dark Mode)
            LinearGradient(
                colors: [
                    Color(hex: stage.start).opacity(isDark ? 0.96 : 0.42),
                    Color(hex: stage.end).opacity(isDark ? 0.96 : 0.34)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Soft radial studio spotlight
            RadialGradient(
                colors: [
                    (isDark ? accent.opacity(0.09) : Color.white.opacity(0.58)),
                    Color.clear
                ],
                center: .center,
                startRadius: 20,
                endRadius: 520
            )

            // Ultra-fine inset hairline frame to ground the stage
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isDark ? Color.white.opacity(0.08) : Color(hex: "1C1E26").opacity(0.06),
                    lineWidth: 0.75
                )
                .padding(10)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Sleek compact pill swatch bar for switching between the 6 Ontide themes directly in the toolbar.
struct GlassThemePillBar: View {
    @ObservedObject private var appearance = AppAppearance.shared
    let palette: StudioPalette

    var body: some View {
        HStack(spacing: 5) {
            ForEach(GlassTheme.allCases) { option in
                let selected = appearance.theme == option
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        appearance.selectTheme(option)
                    }
                } label: {
                    Circle()
                        .fill(option.swatchGradient(forDarkMode: palette.isDark))
                        .frame(width: 14, height: 14)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    selected
                                        ? palette.textPrimary
                                        : (palette.isDark || option.isDark ? Color.white.opacity(0.28) : Color.black.opacity(0.14)),
                                    lineWidth: selected ? 1.8 : 0.75
                                )
                        )
                        .scaleEffect(selected ? 1.15 : 1.0)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help(option.title)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(palette.segmentBackground)
                .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 0.5))
        )
        .animation(.easeOut(duration: 0.16), value: appearance.theme)
    }
}

/// Six-swatch theme picker shared by Settings.
struct GlassThemeSwatchPicker: View {
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @Environment(\.colorScheme) private var colorScheme
    var swatchHeight: CGFloat = 34

    var body: some View {
        let palette = StudioPalette(colorScheme: colorScheme, theme: appearance.theme)
        HStack(spacing: 10) {
            ForEach(GlassTheme.allCases) { option in
                let selected = appearance.theme == option
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        appearance.selectTheme(option)
                    }
                } label: {
                    VStack(spacing: 5) {
                        option.swatchGradient(forDarkMode: palette.isDark)
                            .frame(maxWidth: .infinity)
                            .frame(height: swatchHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(
                                        selected ? palette.accent : palette.border,
                                        lineWidth: selected ? 2 : 1
                                    )
                            )
                            .shadow(color: selected ? palette.accent.opacity(0.24) : .clear, radius: 4, y: 2)
                        Text(option.title)
                            .font(.system(size: 10, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassPressButtonStyle())
                .focusEffectDisabled()
                .help(option.title)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.16), value: appearance.theme)
    }
}
