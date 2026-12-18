import SwiftUI
import AppKit

/// Calm neutral adaptive surface behind the window chrome. Imported backgrounds
/// stay as a subtle texture rather than competing with the capture preview.
struct GlassSurface: View {
    @ObservedObject private var appearance = AppAppearance.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var neutralOpacity: Double {
        reduceTransparency ? 1 : min(1, max(0.76, 1 - appearance.transparency * 0.28))
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if reduceTransparency {
                    Color(nsColor: .windowBackgroundColor)
                } else {
                    DesktopMaterial()
                    if let image = appearance.backgroundImage {
                        Image(nsImage: image)
                            .resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .blur(radius: 28, opaque: true)
                            .saturation(0.18)
                            .opacity(0.10)
                    }
                    Color(nsColor: .windowBackgroundColor)
                        .opacity(neutralOpacity)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DesktopMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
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
