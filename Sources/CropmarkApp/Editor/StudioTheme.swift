import AppKit
import SwiftUI

public enum StudioTheme {
    /// Cropmark signature vermilion-coral accent.
    public static let brandAccent = Color(red: 0.965, green: 0.302, blue: 0.247)
    public static let brandAccentHover = Color(red: 0.985, green: 0.352, blue: 0.295)

    public static func hairline(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.085)
    }

    public static func subtleBorder(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12)
    }

    public static func cardFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.03)
    }

    public static func wellFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white.opacity(0.065) : Color.black.opacity(0.05)
    }

    public static func primaryCTAFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white : Color(red: 0.098, green: 0.102, blue: 0.118)
    }

    public static func primaryCTAForeground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(red: 0.098, green: 0.102, blue: 0.118) : Color.white
    }

    public static func activeToolFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color.white : Color(red: 0.098, green: 0.102, blue: 0.118)
    }

    public static func activeToolForeground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? Color(red: 0.098, green: 0.102, blue: 0.118) : Color.white
    }
}

public struct StudioSectionHeader<Trailing: View>: View {
    public let title: String
    @ViewBuilder public let trailing: () -> Trailing

    public init(_ title: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.trailing = trailing
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.75)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer(minLength: 4)
            trailing()
        }
    }
}

public extension StudioSectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

public struct StudioIconButton: View {
    public let symbol: String
    public let helpText: String
    public var disabled: Bool = false
    public var isActive: Bool = false
    public var isDestructive: Bool = false
    public var size: CGFloat = 26
    public var iconSize: CGFloat = 12
    public let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var isPressed = false

    public init(
        symbol: String,
        helpText: String,
        disabled: Bool = false,
        isActive: Bool = false,
        isDestructive: Bool = false,
        size: CGFloat = 26,
        iconSize: CGFloat = 12,
        action: @escaping () -> Void
    ) {
        self.symbol = symbol
        self.helpText = helpText
        self.disabled = disabled
        self.isActive = isActive
        self.isDestructive = isDestructive
        self.size = size
        self.iconSize = iconSize
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: isActive ? .semibold : .medium))
                .foregroundStyle(foregroundColor)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(backgroundColor)
                )
                .scaleEffect(isPressed ? 0.94 : 1.0)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !disabled, !isPressed {
                        withAnimation(.easeOut(duration: 0.08)) { isPressed = true }
                    }
                }
                .onEnded { _ in
                    if isPressed {
                        withAnimation(.easeOut(duration: 0.12)) { isPressed = false }
                    }
                }
        )
    }

    private var foregroundColor: Color {
        if disabled {
            return .secondary.opacity(0.36)
        }
        if isDestructive && isHovered {
            return StudioTheme.brandAccent
        }
        if isActive {
            return StudioTheme.brandAccent
        }
        return isHovered ? .primary : .primary.opacity(0.82)
    }

    private var backgroundColor: Color {
        if disabled {
            return .clear
        }
        if isDestructive && isHovered {
            return StudioTheme.brandAccent.opacity(0.14)
        }
        if isActive {
            return StudioTheme.brandAccent.opacity(isHovered ? 0.18 : 0.12)
        }
        if isHovered {
            return colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.065)
        }
        return .clear
    }
}

public struct KeycapBadge: View {
    public let text: String
    public var inverted: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    public init(_ text: String, inverted: Bool = false) {
        self.text = text
        self.inverted = inverted
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(inverted ? Color.white.opacity(0.92) : .secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(inverted ? Color.white.opacity(0.18) : StudioTheme.wellFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(
                        inverted ? Color.white.opacity(0.24) : StudioTheme.subtleBorder(for: colorScheme),
                        lineWidth: 0.5
                    )
            )
    }
}

public struct WindowDragArea: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> WindowDragNSView {
        WindowDragNSView()
    }

    public func updateNSView(_ nsView: WindowDragNSView, context: Context) {}
}

public final class WindowDragNSView: NSView {
    public override var mouseDownCanMoveWindow: Bool { true }

    public override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.performZoom(nil)
            return
        }
        window?.performDrag(with: event)
    }
}
