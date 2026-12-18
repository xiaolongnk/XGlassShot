import SwiftUI
import AppKit

/// Luminous theme mesh behind the window chrome. The capture preview floats on
/// top with its own shadow and never sits inside a nested white card.
struct GlassSurface: View {
    @ObservedObject private var appearance = AppAppearance.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var tintOpacity: Double {
        let base = appearance.theme.winTintBaseAlpha
        if reduceTransparency { return 0.6 }
        let factor = 1 + (0.5 - appearance.transparency) * 0.5
        return min(0.9, max(0.08, base * factor))
    }

    var body: some View {
        let theme = appearance.theme
        ZStack {
            if reduceTransparency {
                theme.pageBackground
                LuminousMeshView(theme: theme).opacity(0.28)
            } else {
                LuminousMeshView(theme: theme)
                    .id(theme)
                    .transition(.opacity)
            }
            theme.winTintColor.opacity(tintOpacity)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(.easeInOut(duration: 0.3), value: appearance.theme)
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
