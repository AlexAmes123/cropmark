import AppKit
import CropmarkCore
import SwiftUI

public struct EditorToolbarView: View {
    @ObservedObject public var store: EditorStore
    public let viewportSize: CGSize
    public let onExport: () -> Void
    public let onPin: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var toolSelectionNamespace
    @State private var showStylePopover = false
    @State private var hoverCopy = false
    @State private var hoverDragChip = false
    @State private var hoverStyleChip = false

    private let primaryTools: [EditorTool] = [.select, .crop]
    private let annotationTools: [EditorTool] = [
        .arrow, .rectangle, .ellipse, .highlight, .pen, .text, .stepBadge, .redact
    ]

    public init(
        store: EditorStore,
        viewportSize: CGSize,
        onExport: @escaping () -> Void,
        onPin: @escaping () -> Void
    ) {
        self.store = store
        self.viewportSize = viewportSize
        self.onExport = onExport
        self.onPin = onPin
    }

    public var body: some View {
        ZStack {
            WindowDragArea()

            HStack(spacing: 8) {
                leftZone
                Spacer(minLength: 8)
                centerToolDock
                Spacer(minLength: 8)
                rightZone
            }
            .padding(.leading, 78)
            .padding(.trailing, 12)
        }
        .frame(height: 46)
        .background(.bar)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(StudioTheme.hairline(for: colorScheme))
                .frame(height: 1)
        }
    }

    // MARK: - Left Zone

    private var leftZone: some View {
        HStack(spacing: 6) {
            HStack(spacing: 1) {
                StudioIconButton(
                    symbol: "arrow.uturn.backward",
                    helpText: "Undo (⌘Z)",
                    disabled: !store.canUndo
                ) {
                    store.send(.undo)
                }
                StudioIconButton(
                    symbol: "arrow.uturn.forward",
                    helpText: "Redo (⌘⇧Z)",
                    disabled: !store.canRedo
                ) {
                    store.send(.redo)
                }
            }

            toolbarDivider

            Button {
                showStylePopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(cgColor: store.state.activeStyle.strokeColor.cgColor))
                        .frame(width: 12, height: 12)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.75)
                        )
                    Text("\(Int(store.state.activeStyle.strokeWidth.rounded()))pt")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.secondary.opacity(0.7))
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            hoverStyleChip || showStylePopover
                                ? Color.primary.opacity(0.09)
                                : StudioTheme.wellFill(for: colorScheme)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(StudioTheme.hairline(for: colorScheme), lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
            .help("Quick Color & Stroke Style")
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) { hoverStyleChip = hovering }
            }
            .popover(isPresented: $showStylePopover, arrowEdge: .bottom) {
                quickStylePopover
            }
        }
    }

    private var quickStylePopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                StudioSectionHeader("Color")
                HStack(spacing: 7) {
                    ForEach(RGBAColor.palette, id: \.self) { swatch in
                        ToolbarSwatchButton(
                            color: swatch,
                            isSelected: store.state.activeStyle.strokeColor == swatch
                        ) {
                            store.send(.updateStrokeColor(swatch))
                        }
                    }
                }
            }

            Divider().opacity(0.5)

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    StudioSectionHeader("Stroke Width")
                    Text("\(Int(store.state.activeStyle.strokeWidth.rounded())) pt")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }

                Slider(
                    value: Binding(
                        get: { Double(min(18, max(2, store.state.activeStyle.strokeWidth))) },
                        set: { store.send(.updateStrokeWidth(CGFloat($0.rounded()))) }
                    ),
                    in: 2...18,
                    step: 1
                )
                .controlSize(.small)

                HStack(spacing: 5) {
                    ForEach([2, 4, 6, 8, 12], id: \.self) { preset in
                        let isActive = Int(store.state.activeStyle.strokeWidth.rounded()) == preset
                        Button {
                            store.send(.updateStrokeWidth(CGFloat(preset)))
                        } label: {
                            Text("\(preset)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(isActive ? StudioTheme.activeToolForeground(for: colorScheme) : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                        .fill(isActive ? StudioTheme.activeToolFill(for: colorScheme) : StudioTheme.wellFill(for: colorScheme))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 248)
    }

    // MARK: - Center Zone

    private var centerToolDock: some View {
        HStack(spacing: 2) {
            ForEach(primaryTools) { tool in
                ToolbarToolButton(
                    tool: tool,
                    isActive: store.state.activeTool == tool,
                    namespace: toolSelectionNamespace
                ) {
                    selectTool(tool)
                }
            }

            Rectangle()
                .fill(StudioTheme.hairline(for: colorScheme))
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)

            ForEach(annotationTools) { tool in
                ToolbarToolButton(
                    tool: tool,
                    isActive: store.state.activeTool == tool,
                    namespace: toolSelectionNamespace
                ) {
                    selectTool(tool)
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(StudioTheme.wellFill(for: colorScheme))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(StudioTheme.hairline(for: colorScheme), lineWidth: 0.75)
        )
        .animation(.spring(response: 0.22, dampingFraction: 0.84), value: store.state.activeTool)
    }

    // MARK: - Right Zone

    private var rightZone: some View {
        HStack(spacing: 5) {
            HStack(spacing: 1) {
                StudioIconButton(
                    symbol: store.isRecognizingText ? "hourglass" : "doc.text.viewfinder",
                    helpText: "Copy Text (OCR)",
                    disabled: store.isRecognizingText
                ) {
                    store.runOCRCopy()
                }

                StudioIconButton(
                    symbol: "pin",
                    helpText: "Pin Floating Window (⌘P)"
                ) {
                    onPin()
                }
            }

            // Drag PNG export chip
            HStack(spacing: 3) {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(Color.primary.opacity(hoverDragChip ? 1.0 : 0.8))
            .frame(width: 26, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .fill(hoverDragChip ? Color.primary.opacity(0.11) : StudioTheme.wellFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(StudioTheme.subtleBorder(for: colorScheme), lineWidth: 0.75)
            )
            .help("Drag PNG directly into Slack, GitHub, or Finder")
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) { hoverDragChip = hovering }
            }
            .onDrag {
                if let url = store.createDragFileURL() {
                    return NSItemProvider(contentsOf: url) ?? NSItemProvider()
                }
                return NSItemProvider()
            }

            Button {
                store.copyToClipboard()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("Copy")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(StudioTheme.primaryCTAForeground(for: colorScheme))
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(
                    Capsule(style: .continuous)
                        .fill(StudioTheme.primaryCTAFill(for: colorScheme))
                        .opacity(hoverCopy ? 0.88 : 1.0)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.25) : Color.black.opacity(0.12),
                            lineWidth: 0.5
                        )
                )
            }
            .buttonStyle(.plain)
            .help("Copy Image to Clipboard (⌘C)")
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) { hoverCopy = hovering }
            }

            HStack(spacing: 1) {
                StudioIconButton(
                    symbol: "square.and.arrow.down",
                    helpText: "Quick Save to Desktop (⌘S)"
                ) {
                    store.quickSave()
                }

                StudioIconButton(
                    symbol: "square.and.arrow.up",
                    helpText: "Export… (⌘⇧S)"
                ) {
                    onExport()
                }

                StudioIconButton(
                    symbol: "sidebar.right",
                    helpText: "Toggle Inspector (⌘\\)",
                    isActive: store.isInspectorVisible
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        store.isInspectorVisible.toggle()
                    }
                }
            }
        }
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(StudioTheme.hairline(for: colorScheme))
            .frame(width: 1, height: 18)
    }

    private func selectTool(_ tool: EditorTool) {
        store.send(.selectTool(tool))
        if tool == .crop {
            store.zoomToFit(viewportSize: viewportSize)
        }
    }
}

private struct ToolbarToolButton: View {
    let tool: EditorTool
    let isActive: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        let shortcutLabel = String(tool.shortcutKey).uppercased()
        Button(action: action) {
            ZStack {
                if isActive {
                    Capsule(style: .continuous)
                        .fill(tool == .crop ? StudioTheme.brandAccent : StudioTheme.activeToolFill(for: colorScheme))
                        .matchedGeometryEffect(id: "activeToolPill", in: namespace)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.14), radius: 3, y: 1)
                } else if isHovered {
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06))
                }

                Image(systemName: tool.symbolName)
                    .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(foregroundColor)
            }
            .frame(width: 28, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(tool.displayName) (\(shortcutLabel))")
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.1)) { isHovered = hovering }
        }
    }

    private var foregroundColor: Color {
        if isActive {
            return tool == .crop ? .white : StudioTheme.activeToolForeground(for: colorScheme)
        }
        return isHovered ? .primary : .primary.opacity(0.76)
    }
}

private struct ToolbarSwatchButton: View {
    let color: RGBAColor
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(cgColor: color.cgColor))
                .frame(width: 17, height: 17)
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.75)
                )
                .padding(2)
                .overlay(
                    Circle()
                        .strokeBorder(
                            isSelected ? StudioTheme.brandAccent : (isHovered ? Color.primary.opacity(0.32) : Color.clear),
                            lineWidth: isSelected ? 1.75 : 1.0
                        )
                )
                .scaleEffect(isHovered ? 1.12 : 1.0)
        }
        .buttonStyle(.plain)
        .help(color.hexString)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }
}
