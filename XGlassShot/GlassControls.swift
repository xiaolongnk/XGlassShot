import SwiftUI
import AppKit
import Combine

/// Shared press feedback for custom Liquid Glass controls.
struct GlassPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Prototype icon set (24×24 viewBox, 1.85 stroke, rounded caps)

enum GlassIcon {
    case capture, copy, link, ocr, sparkle, folder, trash, ellipsis
    case chevronLeft, chevronRight, chevronDown, gear, play, gif

    var isFilled: Bool { self == .ellipsis }
}

struct GlassIconShape: Shape {
    let icon: GlassIcon

    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch icon {
        case .capture:
            p.move(to: CGPoint(x: 4, y: 8))
            p.addLine(to: CGPoint(x: 4, y: 6))
            p.addQuadCurve(to: CGPoint(x: 6, y: 4), control: CGPoint(x: 4, y: 4))
            p.addLine(to: CGPoint(x: 8, y: 4))

            p.move(to: CGPoint(x: 16, y: 4))
            p.addLine(to: CGPoint(x: 18, y: 4))
            p.addQuadCurve(to: CGPoint(x: 20, y: 6), control: CGPoint(x: 20, y: 4))
            p.addLine(to: CGPoint(x: 20, y: 8))

            p.move(to: CGPoint(x: 20, y: 16))
            p.addLine(to: CGPoint(x: 20, y: 18))
            p.addQuadCurve(to: CGPoint(x: 18, y: 20), control: CGPoint(x: 20, y: 20))
            p.addLine(to: CGPoint(x: 16, y: 20))

            p.move(to: CGPoint(x: 8, y: 20))
            p.addLine(to: CGPoint(x: 6, y: 20))
            p.addQuadCurve(to: CGPoint(x: 4, y: 18), control: CGPoint(x: 4, y: 20))
            p.addLine(to: CGPoint(x: 4, y: 16))

        case .copy:
            p.addRoundedRect(in: CGRect(x: 9, y: 9, width: 13, height: 13),
                             cornerSize: CGSize(width: 2, height: 2))
            p.move(to: CGPoint(x: 5, y: 15))
            p.addLine(to: CGPoint(x: 4, y: 15))
            p.addQuadCurve(to: CGPoint(x: 2, y: 13), control: CGPoint(x: 2, y: 15))
            p.addLine(to: CGPoint(x: 2, y: 4))
            p.addQuadCurve(to: CGPoint(x: 4, y: 2), control: CGPoint(x: 2, y: 2))
            p.addLine(to: CGPoint(x: 13, y: 2))
            p.addQuadCurve(to: CGPoint(x: 15, y: 4), control: CGPoint(x: 15, y: 2))
            p.addLine(to: CGPoint(x: 15, y: 5))

        case .ocr:
            p.move(to: CGPoint(x: 4, y: 7))
            p.addLine(to: CGPoint(x: 4, y: 5))
            p.addQuadCurve(to: CGPoint(x: 5, y: 4), control: CGPoint(x: 4, y: 4))
            p.addLine(to: CGPoint(x: 7, y: 4))

            p.move(to: CGPoint(x: 17, y: 4))
            p.addLine(to: CGPoint(x: 19, y: 4))
            p.addQuadCurve(to: CGPoint(x: 20, y: 5), control: CGPoint(x: 20, y: 4))
            p.addLine(to: CGPoint(x: 20, y: 7))

            p.move(to: CGPoint(x: 20, y: 17))
            p.addLine(to: CGPoint(x: 20, y: 19))
            p.addQuadCurve(to: CGPoint(x: 19, y: 20), control: CGPoint(x: 20, y: 20))
            p.addLine(to: CGPoint(x: 17, y: 20))

            p.move(to: CGPoint(x: 7, y: 20))
            p.addLine(to: CGPoint(x: 5, y: 20))
            p.addQuadCurve(to: CGPoint(x: 4, y: 19), control: CGPoint(x: 4, y: 20))
            p.addLine(to: CGPoint(x: 4, y: 17))

            p.move(to: CGPoint(x: 8, y: 10))
            p.addLine(to: CGPoint(x: 16, y: 10))
            p.move(to: CGPoint(x: 8, y: 14))
            p.addLine(to: CGPoint(x: 13, y: 14))

        case .sparkle:
            p.move(to: CGPoint(x: 12, y: 3))
            p.addLine(to: CGPoint(x: 13.9, y: 8.8))
            p.addLine(to: CGPoint(x: 20, y: 10))
            p.addLine(to: CGPoint(x: 13.9, y: 11.2))
            p.addLine(to: CGPoint(x: 12, y: 17))
            p.addLine(to: CGPoint(x: 10.1, y: 11.2))
            p.addLine(to: CGPoint(x: 4, y: 10))
            p.addLine(to: CGPoint(x: 10.1, y: 8.8))
            p.closeSubpath()

        case .folder:
            p.move(to: CGPoint(x: 22, y: 19))
            p.addQuadCurve(to: CGPoint(x: 20, y: 21), control: CGPoint(x: 22, y: 21))
            p.addLine(to: CGPoint(x: 4, y: 21))
            p.addQuadCurve(to: CGPoint(x: 2, y: 19), control: CGPoint(x: 2, y: 21))
            p.addLine(to: CGPoint(x: 2, y: 5))
            p.addQuadCurve(to: CGPoint(x: 4, y: 3), control: CGPoint(x: 2, y: 3))
            p.addLine(to: CGPoint(x: 9, y: 3))
            p.addLine(to: CGPoint(x: 11, y: 6))
            p.addLine(to: CGPoint(x: 20, y: 6))
            p.addQuadCurve(to: CGPoint(x: 22, y: 8), control: CGPoint(x: 22, y: 6))
            p.closeSubpath()

        case .trash:
            p.move(to: CGPoint(x: 3, y: 6))
            p.addLine(to: CGPoint(x: 21, y: 6))
            p.move(to: CGPoint(x: 19, y: 6))
            p.addLine(to: CGPoint(x: 18, y: 20))
            p.addQuadCurve(to: CGPoint(x: 16, y: 22), control: CGPoint(x: 18, y: 22))
            p.addLine(to: CGPoint(x: 8, y: 22))
            p.addQuadCurve(to: CGPoint(x: 6, y: 20), control: CGPoint(x: 6, y: 22))
            p.addLine(to: CGPoint(x: 5, y: 6))
            p.move(to: CGPoint(x: 10, y: 11))
            p.addLine(to: CGPoint(x: 10, y: 17))
            p.move(to: CGPoint(x: 14, y: 11))
            p.addLine(to: CGPoint(x: 14, y: 17))

        case .ellipsis:
            p.addEllipse(in: CGRect(x: 3.5, y: 10.5, width: 3, height: 3))
            p.addEllipse(in: CGRect(x: 10.5, y: 10.5, width: 3, height: 3))
            p.addEllipse(in: CGRect(x: 17.5, y: 10.5, width: 3, height: 3))

        case .chevronLeft:
            p.move(to: CGPoint(x: 15, y: 18))
            p.addLine(to: CGPoint(x: 9, y: 12))
            p.addLine(to: CGPoint(x: 15, y: 6))

        case .chevronRight:
            p.move(to: CGPoint(x: 9, y: 18))
            p.addLine(to: CGPoint(x: 15, y: 12))
            p.addLine(to: CGPoint(x: 9, y: 6))

        case .chevronDown, .link, .gear, .play, .gif:
            break
        }
        let scale = min(rect.width, rect.height) / 24
        let transform = CGAffineTransform(translationX: rect.midX - 12 * scale,
                                          y: rect.midY - 12 * scale)
            .scaledBy(x: scale, y: scale)
        return p.applying(transform)
    }
}

struct GlassIconView: View {
    let icon: GlassIcon
    var size: CGFloat = 15

    var body: some View {
        Group {
            switch icon {
            case .gear:
                Image(systemName: "gearshape")
                    .font(.system(size: size * 0.94, weight: .medium))
            case .link:
                Image(systemName: "link")
                    .font(.system(size: size * 0.94, weight: .semibold))
            case .chevronDown:
                Image(systemName: "chevron.down")
                    .font(.system(size: size * 0.72, weight: .semibold))
            case .play:
                Image(systemName: "play.fill")
                    .font(.system(size: size * 0.82, weight: .semibold))
            case .gif:
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: size * 0.88, weight: .medium))
            default:
                if icon.isFilled {
                    GlassIconShape(icon: icon).fill(style: FillStyle())
                } else {
                    GlassIconShape(icon: icon)
                        .stroke(style: StrokeStyle(lineWidth: 1.85 * size / 24,
                                                   lineCap: .round, lineJoin: .round))
                }
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Reusable glass surfaces

/// Filled glass shape with crisp border, inset specular rim and two-layer shadow.
struct GlassSurfaceBackground<Shape: InsettableShape>: View {
    let shape: Shape
    var fill: Color
    var border: Color
    var specularTop: Color
    var specularBottom: Color
    var shadow1: GlassShadowLayer? = nil
    var shadow2: GlassShadowLayer? = nil
    var lineWidth: CGFloat = 1
    var frosted = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if frosted && !reduceTransparency {
                shape.fill(.ultraThinMaterial)
            }
            shape.fill(fill)
            shape.strokeBorder(border, lineWidth: lineWidth)
            shape.strokeBorder(
                LinearGradient(stops: [
                    .init(color: specularTop, location: 0),
                    .init(color: specularTop.opacity(0), location: 0.45),
                    .init(color: specularBottom, location: 1)
                ], startPoint: .top, endPoint: .bottom),
                lineWidth: 1.5
            )
        }
        .compositingGroup()
        .shadow(color: shadow1?.color ?? .clear, radius: shadow1?.radius ?? 0, x: 0, y: shadow1?.y ?? 0)
        .shadow(color: shadow2?.color ?? .clear, radius: shadow2?.radius ?? 0, x: 0, y: shadow2?.y ?? 0)
    }
}

/// Crystal refractive circular navigation control (36pt, gentles hover scale).
struct GlassArrowButton: View {
    let title: String
    let icon: GlassIcon
    let action: () -> Void
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @ObservedObject private var appearance = AppAppearance.shared

    var body: some View {
        let theme = appearance.theme
        Button(action: action) {
            GlassIconView(icon: icon, size: 15)
                .foregroundStyle(theme.textPrimary)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
                .background(
                    GlassSurfaceBackground(
                        shape: Circle(),
                        fill: isHovered ? theme.glassHi : theme.glassDock,
                        border: theme.glassBorder,
                        specularTop: theme.glassSpecularTop,
                        specularBottom: theme.glassSpecularBottom,
                        shadow1: theme.dockShadows.first,
                        shadow2: theme.dockShadows.count > 1 ? theme.dockShadows[1] : nil,
                        frosted: true
                    )
                )
                .overlay(Circle().strokeBorder(theme.textPrimary.opacity(isFocused ? 0.45 : 0), lineWidth: 1.5))
                .scaleEffect(isHovered ? 1.08 : 1)
                .opacity(isEnabled ? (isHovered ? 1 : 0.76) : 0.35)
        }
        .buttonStyle(GlassPressButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .accessibilityLabel(title)
        .help(title)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.18), value: isHovered)
    }
}

// MARK: - Floating dock action button

enum GlassDockButtonKind {
    case normal, primary, active, iconOnly
}

struct GlassDockButton<Label: View>: View {
    var kind: GlassDockButtonKind = .normal
    var danger = false
    let help: String
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @ObservedObject private var appearance = AppAppearance.shared

    var body: some View {
        let theme = appearance.theme
        let isPrimary = kind == .primary
        let isActive = kind == .active
        let isIconOnly = kind == .iconOnly
        let foreground: Color = {
            if isPrimary { return theme.primaryForeground }
            if isActive { return theme.activeForeground }
            if danger && isHovered { return Color(hex: "ef4444") }
            return theme.textPrimary
        }()
        Button(action: action) {
            label()
                .font(.system(size: 13, weight: isPrimary || isActive ? .semibold : .medium))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .padding(.horizontal, isIconOnly ? 0 : (isPrimary ? 16 : 12))
                .frame(height: 36)
                .frame(width: isIconOnly ? 36 : nil)
                .contentShape(Capsule())
                .background(background(theme: theme, isPrimary: isPrimary, isActive: isActive))
                .overlay(Capsule().strokeBorder(theme.textPrimary.opacity(isFocused ? 0.4 : 0), lineWidth: 1.5))
                .offset(y: isPrimary && isHovered ? -0.5 : 0)
                .opacity(isEnabled ? 1 : 0.42)
        }
        .buttonStyle(GlassPressButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .help(help)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }

    @ViewBuilder
    private func background(theme: GlassTheme, isPrimary: Bool, isActive: Bool) -> some View {
        if isPrimary {
            Capsule()
                .fill(LinearGradient(colors: theme.primaryGradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Capsule().fill(Color.white.opacity(isHovered ? 0.08 : 0)))
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(theme.isDark ? 0.5 : 0.22), .clear],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 1
                    )
                )
                .compositingGroup()
                .shadow(color: theme.primaryShadow.color, radius: theme.primaryShadow.radius, x: 0, y: theme.primaryShadow.y)
        } else if isActive {
            Capsule().fill(theme.activeBackground)
        } else if danger && isHovered {
            Capsule().fill(Color(hex: "ef4444").opacity(0.14))
        } else {
            Capsule().fill(isHovered ? theme.glassHi : Color.clear)
        }
    }
}

// MARK: - Popover chip controls

struct GlassChipLabel: View {
    let text: String
    var highlighted = false
    @ObservedObject private var appearance = AppAppearance.shared

    var body: some View {
        let theme = appearance.theme
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(theme.textPrimary)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(
                GlassSurfaceBackground(
                    shape: RoundedRectangle(cornerRadius: 8, style: .continuous),
                    fill: highlighted ? theme.glassHi : theme.glass,
                    border: theme.glassBorder,
                    specularTop: Color.white.opacity(theme.isDark ? 0.16 : 0.48),
                    specularBottom: .clear
                )
            )
    }
}

struct GlassChipButton: View {
    let text: String
    var help: String = ""
    let action: () -> Void
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @ObservedObject private var appearance = AppAppearance.shared

    var body: some View {
        let theme = appearance.theme
        Button(action: action) {
            GlassChipLabel(text: text, highlighted: isHovered)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(theme.textPrimary.opacity(isFocused ? 0.4 : 0), lineWidth: 1)
                )
        }
        .buttonStyle(GlassPressButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .help(help)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Toast

@MainActor
final class ToastPresenter: ObservableObject {
    enum Style {
        case success, error
    }

    struct Item: Equatable, Identifiable {
        let id = UUID()
        let text: String
        let style: Style
    }

    @Published private(set) var item: Item?
    private var dismissTask: Task<Void, Never>?

    func show(_ text: String, style: Style = .success, duration: TimeInterval = 1.8) {
        dismissTask?.cancel()
        let newItem = Item(text: text, style: style)
        item = newItem
        dismissTask = Task { [weak self] in
            let nanoseconds = UInt64(max(0.05, duration) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            if self?.item?.id == newItem.id { self?.item = nil }
        }
    }
}

struct ToastBanner: View {
    let item: ToastPresenter.Item

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: item.style == .error ? "exclamationmark.triangle.fill" : "checkmark")
                .font(.system(size: 10, weight: .semibold))
            Text(item.text)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color(hex: "0f172a").opacity(0.88)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
        .accessibilityElement(children: .combine)
    }
}
