import SwiftUI
import AppKit

/// Shared press feedback for custom Liquid Glass controls. Custom styles avoid
/// the heavy default focus ring while hover/press still give clear feedback.
struct GlassPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Primary or secondary Liquid Glass capsule action used by the capture dock.
struct GlassPillButton<Label: View>: View {
    var prominent = false
    var height: CGFloat = 32
    var horizontalPadding: CGFloat = 12
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Button(action: action) {
            label()
                .lineLimit(1)
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .contentShape(Capsule())
                .modifier(GlassPillSurface(prominent: prominent,
                                          hovered: isHovered,
                                          focused: isFocused,
                                          enabled: isEnabled,
                                          reduceTransparency: reduceTransparency))
        }
        .buttonStyle(GlassPressButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }
}

private struct GlassPillSurface: ViewModifier {
    let prominent: Bool
    let hovered: Bool
    let focused: Bool
    let enabled: Bool
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if reduceTransparency {
                content
                    .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.12), lineWidth: 0.8))
                    .overlay(Capsule().strokeBorder(.primary.opacity(focused ? 0.45 : 0), lineWidth: 1.5))
                    .opacity(enabled ? 1 : 0.45)
            } else {
                content.glassEffect(glass, in: Capsule())
                    .overlay(Capsule().strokeBorder(.primary.opacity(focused ? 0.40 : 0), lineWidth: 1.5))
                    .opacity(enabled ? 1 : 0.45)
            }
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .background(Capsule().fill(prominent ? Color.accentColor.opacity(0.20) : Color.clear))
                .overlay(Capsule().fill(Color.white.opacity(hovered ? 0.14 : 0)))
                .overlay(Capsule().strokeBorder(
                    focused ? Color.primary.opacity(0.45) :
                        (prominent ? Color.accentColor.opacity(0.40) : Color.primary.opacity(hovered ? 0.20 : 0.10)),
                    lineWidth: focused ? 1.5 : 0.8))
                .shadow(color: .black.opacity(0.10), radius: 4, y: 1)
                .opacity(enabled ? 1 : 0.45)
        }
    }

    @available(macOS 26.0, *)
    private var glass: Glass {
        var glass = Glass.regular.interactive(enabled)
        if prominent {
            glass = glass.tint(hovered ? Color.white.opacity(0.22) : Color.accentColor.opacity(0.34))
        } else if hovered {
            glass = glass.tint(Color.white.opacity(0.20))
        }
        return glass
    }
}

/// Subtle frosted circular history navigation button.
struct GlassCircleButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30)
                .contentShape(Circle())
                .modifier(GlassCircleSurface(hovered: isHovered,
                                             focused: isFocused,
                                             enabled: isEnabled,
                                             reduceTransparency: reduceTransparency))
        }
        .buttonStyle(GlassPressButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .accessibilityLabel(title)
        .help(title)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }
}

private struct GlassCircleSurface: ViewModifier {
    let hovered: Bool
    let focused: Bool
    let enabled: Bool
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if reduceTransparency {
                content
                    .background(Color(nsColor: .controlBackgroundColor), in: Circle())
                    .overlay(Circle().strokeBorder(.primary.opacity(0.12), lineWidth: 0.8))
                    .overlay(Circle().strokeBorder(.primary.opacity(focused ? 0.45 : 0), lineWidth: 1.5))
                    .opacity(enabled ? 1 : 0.35)
            } else {
                content.glassEffect(glass, in: Circle())
                    .overlay(Circle().strokeBorder(.primary.opacity(focused ? 0.40 : 0), lineWidth: 1.5))
                    .opacity(enabled ? 1 : 0.35)
            }
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().fill(Color.white.opacity(hovered ? 0.16 : 0)))
                .overlay(Circle().strokeBorder(
                    focused ? Color.primary.opacity(0.45) : Color.primary.opacity(hovered ? 0.18 : 0.10),
                    lineWidth: focused ? 1.5 : 0.8))
                .shadow(color: .black.opacity(0.10), radius: 4, y: 1)
                .opacity(enabled ? 1 : 0.35)
        }
    }

    @available(macOS 26.0, *)
    private var glass: Glass {
        var glass = Glass.regular.interactive(enabled)
        if hovered { glass = glass.tint(Color.white.opacity(0.22)) }
        return glass
    }
}

/// Floating Liquid Glass tray behind the capture dock.
struct GlassDockModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if reduceTransparency {
                content
                    .background(Color(nsColor: .controlBackgroundColor), in: shape)
                    .overlay(shape.strokeBorder(.primary.opacity(0.10), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.10), radius: 10, y: 3)
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.09), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

extension View {
    func glassDock(cornerRadius: CGFloat = 22) -> some View {
        modifier(GlassDockModifier(cornerRadius: cornerRadius))
    }
}

/// Quiet metadata control matching the dock's secondary text hierarchy.
struct DockMetadataButton<Label: View>: View {
    let help: String
    let action: () -> Void
    @ViewBuilder var label: () -> Label
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            label()
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .contentShape(Capsule())
                .background(Capsule().fill(Color.primary.opacity(isHovered || isFocused ? 0.08 : 0)))
                .overlay(Capsule().strokeBorder(.primary.opacity(isFocused ? 0.35 : 0), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .focusEffectDisabled()
        .help(help)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}
