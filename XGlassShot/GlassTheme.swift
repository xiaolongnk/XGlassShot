import SwiftUI
import AppKit

struct GlassShadowLayer {
    let color: Color
    let radius: CGFloat
    let y: CGFloat
}

/// Three user-selectable luminous Liquid Glass palettes. Values mirror the
/// approved v3 prototype (Aurora Sunset, Ocean Mist, Midnight Prism).
enum GlassTheme: String, CaseIterable, Identifiable {
    case aurora, ocean, midnight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aurora: return "Aurora Sunset".localized
        case .ocean: return "Ocean Mist".localized
        case .midnight: return "Midnight Prism".localized
        }
    }

    struct Blob {
        let center: CGPoint
        let size: CGSize
        let color: Color
        let alpha: Double
        let end: CGFloat
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color {
        Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a)
    }

    var pageBackground: Color {
        switch self {
        case .aurora: return Color(hex: "eef1f7")
        case .ocean: return Color(hex: "ebf3fa")
        case .midnight: return Color(hex: "090c14")
        }
    }

    var baseColors: [Color] {
        switch self {
        case .aurora:
            return [Color(hex: "f3f6ff"), Color(hex: "faf5ff"), Color(hex: "fff7ed")]
        case .ocean:
            return [Color(hex: "eff6ff"), Color(hex: "f0fdfa"), Color(hex: "eef2ff")]
        case .midnight:
            return [Color(hex: "0d1221"), Color(hex: "151428"), Color(hex: "171122")]
        }
    }

    var gradientAngle: Double {
        self == .midnight ? 145 : 135
    }

    var blobs: [Blob] {
        switch self {
        case .aurora:
            return [
                Blob(center: CGPoint(x: 0.14, y: 0.18), size: CGSize(width: 0.62, height: 0.58), color: Self.rgb(125, 211, 252), alpha: 0.72, end: 0.72),
                Blob(center: CGPoint(x: 0.86, y: 0.22), size: CGSize(width: 0.58, height: 0.60), color: Self.rgb(251, 182, 206), alpha: 0.70, end: 0.72),
                Blob(center: CGPoint(x: 0.78, y: 0.86), size: CGSize(width: 0.64, height: 0.62), color: Self.rgb(253, 186, 116), alpha: 0.65, end: 0.72),
                Blob(center: CGPoint(x: 0.22, y: 0.84), size: CGSize(width: 0.56, height: 0.56), color: Self.rgb(167, 139, 250), alpha: 0.62, end: 0.72)
            ]
        case .ocean:
            return [
                Blob(center: CGPoint(x: 0.15, y: 0.15), size: CGSize(width: 0.64, height: 0.60), color: Self.rgb(96, 165, 250), alpha: 0.70, end: 0.72),
                Blob(center: CGPoint(x: 0.88, y: 0.24), size: CGSize(width: 0.58, height: 0.60), color: Self.rgb(94, 234, 212), alpha: 0.62, end: 0.72),
                Blob(center: CGPoint(x: 0.75, y: 0.88), size: CGSize(width: 0.60, height: 0.60), color: Self.rgb(165, 180, 252), alpha: 0.72, end: 0.72),
                Blob(center: CGPoint(x: 0.18, y: 0.82), size: CGSize(width: 0.54, height: 0.54), color: Self.rgb(129, 140, 248), alpha: 0.52, end: 0.72)
            ]
        case .midnight:
            return [
                Blob(center: CGPoint(x: 0.16, y: 0.18), size: CGSize(width: 0.60, height: 0.56), color: Self.rgb(56, 189, 248), alpha: 0.42, end: 0.70),
                Blob(center: CGPoint(x: 0.84, y: 0.20), size: CGSize(width: 0.56, height: 0.58), color: Self.rgb(192, 132, 252), alpha: 0.44, end: 0.70),
                Blob(center: CGPoint(x: 0.78, y: 0.84), size: CGSize(width: 0.62, height: 0.58), color: Self.rgb(251, 146, 60), alpha: 0.34, end: 0.70),
                Blob(center: CGPoint(x: 0.20, y: 0.82), size: CGSize(width: 0.56, height: 0.56), color: Self.rgb(99, 102, 241), alpha: 0.42, end: 0.70)
            ]
        }
    }

    var winTintBaseAlpha: Double {
        self == .midnight ? 0.42 : 0.34
    }

    var winTintColor: Color {
        self == .midnight ? Self.rgb(20, 22, 34) : .white
    }

    var winRim: Color {
        self == .midnight ? Color.white.opacity(0.24) : Color.white.opacity(0.92)
    }

    var winOuter: Color {
        self == .midnight ? Color.black.opacity(0.65) : Color(hex: "0f172a").opacity(0.12)
    }

    var textPrimary: Color {
        self == .midnight ? Color(hex: "f8fafc") : Color(hex: "0f172a")
    }

    var textSecondary: Color {
        self == .midnight ? Color(hex: "f8fafc").opacity(0.66) : Color(hex: "0f172a").opacity(0.62)
    }

    var glass: Color {
        self == .midnight ? Color.white.opacity(0.11) : Color.white.opacity(0.50)
    }

    var glassHi: Color {
        self == .midnight ? Color.white.opacity(0.20) : Color.white.opacity(0.76)
    }

    var glassDock: Color {
        self == .midnight ? Self.rgb(28, 30, 46, 0.56) : Color.white.opacity(0.56)
    }

    var glassBorder: Color {
        self == .midnight ? Color.white.opacity(0.20) : Color.white.opacity(0.78)
    }

    var glassEdge: Color {
        self == .midnight ? Color.white.opacity(0.08) : Color(hex: "0f172a").opacity(0.07)
    }

    var glassSpecularTop: Color {
        self == .midnight ? Color.white.opacity(0.28) : Color.white.opacity(0.96)
    }

    var glassSpecularBottom: Color {
        self == .midnight ? Color.white.opacity(0.06) : Color.white.opacity(0.35)
    }

    var dockShadows: [GlassShadowLayer] {
        if self == .midnight {
            return [GlassShadowLayer(color: .black.opacity(0.52), radius: 27, y: 22)]
        }
        return [
            GlassShadowLayer(color: Self.rgb(79, 70, 229, 0.14), radius: 21, y: 18),
            GlassShadowLayer(color: Color(hex: "0f172a").opacity(0.07), radius: 6, y: 4)
        ]
    }

    var capturePillShadow: GlassShadowLayer {
        GlassShadowLayer(color: Color(hex: "0f172a").opacity(0.06), radius: 7, y: 4)
    }

    var filmstripShadow: GlassShadowLayer {
        GlassShadowLayer(color: Color(hex: "0f172a").opacity(0.08), radius: 13, y: 10)
    }

    var primaryGradient: [Color] {
        self == .midnight ? [Color(hex: "ffffff"), Color(hex: "e2e8f0")] : [Color(hex: "1e293b"), Color(hex: "0f172a")]
    }

    var primaryForeground: Color {
        self == .midnight ? Color(hex: "0f172a") : .white
    }

    var primaryShadow: GlassShadowLayer {
        GlassShadowLayer(color: Color(hex: "0f172a").opacity(0.22), radius: 8, y: 6)
    }

    var chip: Color {
        self == .midnight ? Color.white.opacity(0.12) : Color.white.opacity(0.45)
    }

    var divider: Color {
        self == .midnight ? Color.white.opacity(0.14) : Color(hex: "0f172a").opacity(0.09)
    }

    var activeBackground: Color {
        self == .midnight ? Self.rgb(167, 139, 250, 0.25) : Self.rgb(99, 102, 241, 0.22)
    }

    var activeForeground: Color {
        self == .midnight ? Color(hex: "c4b5fd") : Color(hex: "4f46e5")
    }

    var nativeAppearance: NSAppearance.Name {
        self == .midnight ? .darkAqua : .aqua
    }

    var placeholderGradients: [[Color]] {
        self == .midnight
            ? [[Color(hex: "3b4a6b"), Color(hex: "1b2238")], [Color(hex: "4c3a75"), Color(hex: "241b3d")], [Color(hex: "6b4a55"), Color(hex: "2d2030")]]
            : [[Color(hex: "ffffff"), Color(hex: "dbeafe")], [Color(hex: "1e293b"), Color(hex: "0f172a")], [Color(hex: "e0e7ff"), Color(hex: "fbcfe8")]]
    }
}

/// Draws the prototype's five-layer CSS mesh (four soft elliptical radial glows
/// over a diagonal base gradient) with CoreGraphics via SwiftUI Canvas.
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

/// Three-swatch theme picker shared by the Preferences popover and Settings.
struct GlassThemeSwatchPicker: View {
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var localization = LocalizationManager.shared
    var swatchWidth: CGFloat = 68
    var swatchHeight: CGFloat = 34

    var body: some View {
        let palette = appearance.theme
        HStack(spacing: 6) {
            ForEach(GlassTheme.allCases) { option in
                let selected = appearance.theme == option
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { appearance.theme = option }
                } label: {
                    VStack(spacing: 4) {
                        LuminousMeshView(theme: option)
                            .overlay(option.winTintColor.opacity(option.winTintBaseAlpha * 0.5))
                            .frame(width: swatchWidth, height: swatchHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(selected ? palette.textPrimary : palette.glassEdge,
                                                  lineWidth: selected ? 2 : 1)
                            )
                            .shadow(color: Color.black.opacity(selected ? 0.16 : 0), radius: 4, y: 2)
                        Text(option.title)
                            .font(.system(size: 9.5, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(width: swatchWidth)
                    }
                }
                .buttonStyle(GlassPressButtonStyle())
                .focusEffectDisabled()
                .help(option.title)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.16), value: appearance.theme)
    }
}
