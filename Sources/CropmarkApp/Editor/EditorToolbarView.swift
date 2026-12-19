import AppKit
import CropmarkCore
import SwiftUI

public struct EditorToolbarView: View {
    @ObservedObject public var store: EditorStore
    public let viewportSize: CGSize
    public let onExport: () -> Void
    public let onPin: () -> Void

    @State private var showStrokePopover = false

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
        HStack(spacing: 8) {
            // 1. Annotation & Crop Tools
            HStack(spacing: 2) {
                ForEach(EditorTool.allCases) { tool in
                    toolButton(for: tool)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )

            toolbarDivider

            // 2. Quick Color Palette
            HStack(spacing: 4) {
                ForEach(RGBAColor.palette, id: \.self) { swatch in
                    colorSwatchButton(swatch)
                }
            }

            // Stroke width popover
            Button {
                showStrokePopover.toggle()
            } label: {
                HStack(spacing: 3) {
                    Circle()
                        .fill(Color.primary)
                        .frame(
                            width: min(10, max(3, store.state.activeStyle.strokeWidth * 0.7)),
                            height: min(10, max(3, store.state.activeStyle.strokeWidth * 0.7))
                        )
                    Text("\(Int(store.state.activeStyle.strokeWidth.rounded()))")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .frame(height: 26)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .help("Stroke Width")
            .popover(isPresented: $showStrokePopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Stroke Width")
                            .font(.system(size: 11.5, weight: .semibold))
                        Spacer()
                        Text("\(Int(store.state.activeStyle.strokeWidth.rounded())) pt")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(min(12, max(2, store.state.activeStyle.strokeWidth))) },
                            set: { store.send(.updateStrokeWidth(CGFloat($0.rounded()))) }
                        ),
                        in: 2...12,
                        step: 1
                    )
                    .frame(width: 150)

                    HStack(spacing: 6) {
                        ForEach([2, 4, 6, 8, 12], id: \.self) { preset in
                            Button("\(preset)") {
                                store.send(.updateStrokeWidth(CGFloat(preset)))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
                .padding(12)
            }

            // Undo / Redo
            HStack(spacing: 2) {
                iconButton(
                    symbol: "arrow.uturn.backward",
                    helpText: "Undo (⌘Z)",
                    disabled: !store.canUndo
                ) {
                    store.send(.undo)
                }
                iconButton(
                    symbol: "arrow.uturn.forward",
                    helpText: "Redo (⌘⇧Z)",
                    disabled: !store.canRedo
                ) {
                    store.send(.redo)
                }
            }

            Spacer(minLength: 4)

            // 3. Zoom Pill
            HStack(spacing: 1) {
                Button {
                    store.zoomOut(viewportSize: viewportSize)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 22, height: 24)
                }
                .buttonStyle(.plain)
                .help("Zoom Out (⌘-)")

                Button {
                    store.zoomToFit(viewportSize: viewportSize)
                } label: {
                    Text("\(store.zoomPercentage)%")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .frame(minWidth: 38, minHeight: 24)
                }
                .buttonStyle(.plain)
                .help("Zoom to Fit (⌘0)")

                Button {
                    store.zoomIn(viewportSize: viewportSize)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 22, height: 24)
                }
                .buttonStyle(.plain)
                .help("Zoom In (⌘+)")
            }
            .padding(.horizontal, 2)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )

            toolbarDivider

            // 4. Smart Utilities: OCR, Pin, Drag-Out PNG Chip
            HStack(spacing: 2) {
                iconButton(
                    symbol: store.isRecognizingText ? "hourglass" : "doc.text.viewfinder",
                    helpText: "Copy Text (OCR)",
                    disabled: store.isRecognizingText
                ) {
                    store.runOCRCopy()
                }

                iconButton(
                    symbol: "pin",
                    helpText: "Pin Floating Window (⌘P)"
                ) {
                    onPin()
                }

                // Draggable PNG chip for dragging straight into Slack, GitHub, Finder, or Mail
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 12, weight: .medium))
                }
                .frame(width: 26, height: 26)
                .foregroundStyle(.primary)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                )
                .help("Drag PNG directly into Slack, GitHub, or Finder")
                .onDrag {
                    if let url = store.createDragFileURL() {
                        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
                    }
                    return NSItemProvider()
                }
            }

            // 5. Primary Export Actions
            Button {
                store.copyToClipboard()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Copy")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 27)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.accentColor)
                )
            }
            .buttonStyle(.plain)
            .help("Copy Image to Clipboard (⌘C)")

            HStack(spacing: 2) {
                iconButton(
                    symbol: "square.and.arrow.down",
                    helpText: "Quick Save to Desktop (⌘S)"
                ) {
                    store.quickSave()
                }

                iconButton(
                    symbol: "square.and.arrow.up",
                    helpText: "Export… (⌘⇧S)"
                ) {
                    onExport()
                }

                iconButton(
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
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(.regularMaterial)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.09))
                .frame(height: 1)
        }
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1, height: 20)
    }

    private func toolButton(for tool: EditorTool) -> some View {
        let isActive = store.state.activeTool == tool
        let shortcutLabel = String(tool.shortcutKey).uppercased()
        return Button {
            store.send(.selectTool(tool))
            if tool == .crop {
                store.zoomToFit(viewportSize: viewportSize)
            }
        } label: {
            Image(systemName: tool.symbolName)
                .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isActive ? Color.accentColor : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(tool.displayName) (\(shortcutLabel))")
    }

    private func colorSwatchButton(_ swatch: RGBAColor) -> some View {
        let isSelected = store.state.activeStyle.strokeColor == swatch
        return Button {
            store.send(.updateStrokeColor(swatch))
        } label: {
            Circle()
                .fill(Color(cgColor: swatch.cgColor))
                .frame(width: 14, height: 14)
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.75)
                )
                .padding(2)
                .overlay(
                    Circle()
                        .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.75)
                )
        }
        .buttonStyle(.plain)
        .help(swatch.hexString)
    }

    private func iconButton(
        symbol: String,
        helpText: String,
        disabled: Bool = false,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(
                    disabled ? Color.secondary.opacity(0.45) : (isActive ? Color.accentColor : Color.primary)
                )
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isActive ? Color.accentColor.opacity(0.14) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
    }
}
