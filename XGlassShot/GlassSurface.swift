import SwiftUI
import AppKit

/// Calm, native macOS Sequoia adaptive palette inspired by CleanShot X.
/// Keeps 85%+ of the window visually quiet so the user's capture takes center stage.
struct StudioPalette {
    let isDark: Bool
    let theme: GlassTheme

    init(colorScheme: ColorScheme, theme: GlassTheme = .morningPeach) {
        self.isDark = (colorScheme == .dark)
        self.theme = theme
    }

    var windowBackground: Color {
        theme.pageBackground(forDarkMode: isDark)
    }

    var surface: Color {
        isDark ? Color(hex: "262629") : Color.white
    }

    var toolbarBackground: Color {
        toolbarGlassVeil
    }

    var sidebarBackground: Color {
        sidebarGlassVeil
    }

    // MARK: - Liquid Glass materiality tokens

    /// Delicate top glass veil for the unified toolbar (scaled by transparency).
    var toolbarGlassVeil: Color {
        isDark ? Color.white.opacity(0.04) : Color.white.opacity(0.32)
    }

    /// Subtle tint over the behind-window blur for history/clipboard rails.
    var sidebarGlassVeil: Color {
        isDark ? Color.black.opacity(0.18) : Color.white.opacity(0.28)
    }

    /// Frosted item-card fill that keeps text and thumbnails crisp on any wallpaper.
    var glassCardFill: Color {
        isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.52)
    }

    /// Top-lit specular rim for glass cards and floating surfaces.
    var glassSpecularRim: Color {
        isDark ? Color.white.opacity(0.26) : Color.white.opacity(0.72)
    }

    /// Crisp 0.5pt top-lit divider between glass panes.
    var glassDivider: Color {
        isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.55)
    }

    var glassTopSpecularGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(isDark ? 0.28 : 0.72),
                Color.white.opacity(0.12)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var border: Color {
        isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.12)
    }

    var hairline: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.075)
    }

    var textPrimary: Color {
        isDark ? Color(hex: "F5F5F7") : Color(hex: "1D1D1F")
    }

    var textSecondary: Color {
        isDark ? Color(hex: "A1A1A6") : Color(hex: "6E6E73")
    }

    var textTertiary: Color {
        isDark ? Color(hex: "7A7A80") : Color(hex: "86868B")
    }

    var segmentBackground: Color {
        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.055)
    }

    var segmentActive: Color {
        isDark ? Color(hex: "3A3A3E") : Color.white
    }

    var segmentShadow: Color {
        isDark ? Color.black.opacity(0.45) : Color.black.opacity(0.10)
    }

    var pillBackground: Color {
        isDark ? Color(hex: "2A2A2E").opacity(0.84) : Color.white.opacity(0.84)
    }

    var pillBorder: Color {
        isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
    }

    var pillShadow: Color {
        isDark ? Color.black.opacity(0.48) : Color.black.opacity(0.12)
    }

    var hoverBackground: Color {
        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.055)
    }

    var accent: Color {
        theme.accentColor(forDarkMode: isDark)
    }

    var accentSoft: Color {
        theme.accentColor(forDarkMode: isDark).opacity(isDark ? 0.22 : 0.13)
    }

    var coral: Color {
        isDark ? Color(hex: "FF453A") : Color(hex: "FF3B30")
    }

    var emerald: Color {
        isDark ? Color(hex: "30D158") : Color(hex: "28A745")
    }

    var previewShadow: Color {
        isDark ? Color.black.opacity(0.52) : Color(hex: "1C1E26").opacity(0.14)
    }

    var beautifyGradient: LinearGradient {
        theme.swatchGradient(forDarkMode: isDark)
    }
}

/// Calm native macOS window backdrop (`#F5F5F7` Light / `#1C1C1E` Dark).
/// Keeps sheets and main window visually cohesive and distraction-free.
struct GlassSurface: View {
    @ObservedObject private var appearance = AppAppearance.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let palette = StudioPalette(colorScheme: colorScheme, theme: appearance.theme)
        let fillOpacity = reduceTransparency
            ? 1.0
            : GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: appearance.transparency)
        ZStack {
            if !reduceTransparency {
                GlassView(
                    material: palette.isDark ? .hudWindow : .popover,
                    blendingMode: .behindWindow
                )
            }
            palette.windowBackground
                .opacity(fillOpacity)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct CaptureActionStyle: ViewModifier {
    var prominent = false
    @ViewBuilder func body(content: Content) -> some View {
        if prominent {
            if #available(macOS 26, *) { content.buttonStyle(.glassProminent) }
            else { content.buttonStyle(.borderedProminent) }
        } else {
            // Content actions sit on an existing material tray; do not add tinted glass.
            content.buttonStyle(.bordered).tint(nil).foregroundStyle(.primary)
        }
    }
}
