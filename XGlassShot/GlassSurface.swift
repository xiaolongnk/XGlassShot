import SwiftUI
import AppKit

/// Calm, native macOS Sequoia adaptive palette inspired by CleanShot X.
/// Keeps 85%+ of the window visually quiet so the user's capture takes center stage.
struct StudioPalette {
    let isDark: Bool

    init(colorScheme: ColorScheme) {
        self.isDark = (colorScheme == .dark)
    }

    var windowBackground: Color {
        isDark ? Color(hex: "1C1C1E") : Color(hex: "F5F5F7")
    }

    var surface: Color {
        isDark ? Color(hex: "262629") : Color.white
    }

    var toolbarBackground: Color {
        isDark ? Color(hex: "222225").opacity(0.86) : Color(hex: "F8F8FA").opacity(0.86)
    }

    var sidebarBackground: Color {
        isDark ? Color(hex: "1C1C1E").opacity(0.95) : Color(hex: "F2F2F5").opacity(0.92)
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
        isDark ? Color(hex: "0A84FF") : Color(hex: "0071E3")
    }

    var accentSoft: Color {
        isDark ? Color(hex: "0A84FF").opacity(0.18) : Color(hex: "0071E3").opacity(0.11)
    }

    var coral: Color {
        isDark ? Color(hex: "FF453A") : Color(hex: "FF3B30")
    }

    var emerald: Color {
        isDark ? Color(hex: "30D158") : Color(hex: "28A745")
    }

    var checkerboardCell: Color {
        isDark ? Color.white.opacity(0.024) : Color.black.opacity(0.022)
    }

    var previewShadow: Color {
        isDark ? Color.black.opacity(0.52) : Color(hex: "0F172A").opacity(0.14)
    }

    var beautifyGradient: LinearGradient {
        if isDark {
            return LinearGradient(
                colors: [Color(hex: "27303F"), Color(hex: "24262B"), Color(hex: "2C2D34")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [Color(hex: "DCE5F2"), Color(hex: "E9EEF5"), Color(hex: "E3E6EE")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// Calm native macOS window backdrop (`#F5F5F7` Light / `#1C1C1E` Dark).
/// Keeps sheets and main window visually cohesive and distraction-free.
struct GlassSurface: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let palette = StudioPalette(colorScheme: colorScheme)
        ZStack {
            palette.windowBackground
            if !reduceTransparency {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .opacity(palette.isDark ? 0.16 : 0.22)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Subtle 10pt transparency checkerboard for the capture stage canvas.
struct StageCheckerboardView: View {
    let cellColor: Color
    let cellSize: CGFloat = 10

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let cols = Int(ceil(size.width / cellSize))
            let rows = Int(ceil(size.height / cellSize))
            var path = Path()
            for row in 0..<rows {
                let startCol = row.isMultiple(of: 2) ? 0 : 1
                var col = startCol
                while col < cols {
                    path.addRect(CGRect(
                        x: CGFloat(col) * cellSize,
                        y: CGFloat(row) * cellSize,
                        width: cellSize,
                        height: cellSize
                    ))
                    col += 2
                }
            }
            context.fill(path, with: .color(cellColor))
        }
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
