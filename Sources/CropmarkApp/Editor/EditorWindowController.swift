import AppKit
import CoreGraphics
import CropmarkCore
import Foundation
import SwiftUI

@MainActor
public final class EditorWindowController: NSWindowController, NSWindowDelegate {
    public let store: EditorStore
    private let onPinImage: @MainActor (CGImage, CGFloat, String) -> Void
    private let onClose: @MainActor (EditorWindowController) -> Void

    private var viewportSize: CGSize = CGSize(width: 900, height: 600)
    private var keyMonitor: Any?

    public init(
        sourceImage: CGImage,
        backingScale: CGFloat = 2.0,
        sourceName: String = "Screenshot",
        initialDocument: CanvasDocument? = nil,
        onPinImage: @escaping @MainActor (CGImage, CGFloat, String) -> Void,
        onClose: @escaping @MainActor (EditorWindowController) -> Void
    ) {
        self.store = EditorStore(
            sourceImage: sourceImage,
            backingScale: backingScale,
            sourceName: sourceName,
            initialDocument: initialDocument
        )
        self.onPinImage = onPinImage
        self.onClose = onClose

        let initialRect = Self.preferredWindowFrame(
            imageSize: CGSize(
                width: CGFloat(sourceImage.width) / max(1.0, backingScale),
                height: CGFloat(sourceImage.height) / max(1.0, backingScale)
            )
        )

        let window = NSWindow(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = sourceName
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unifiedCompact
        let unifiedToolbar = NSToolbar(identifier: "CropmarkUnifiedToolbar")
        unifiedToolbar.showsBaselineSeparator = false
        window.toolbar = unifiedToolbar
        window.minSize = NSSize(width: 920, height: 620)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.setFrame(initialRect, display: false)

        super.init(window: window)
        window.delegate = self

        let rootView = EditorRootView(
            store: store,
            onViewportSizeChange: { [weak self] size in
                self?.viewportSize = size
            },
            onExport: { [weak self] in
                guard let self else { return }
                self.store.exportWithPanel(from: self.window)
            },
            onPin: { [weak self] in
                self?.pinCurrentImage()
            }
        )

        let hostingView = NSHostingView(rootView: rootView)
        window.contentView = hostingView

        installShortcutMonitor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func present() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func windowWillClose(_ notification: Notification) {
        removeShortcutMonitor()
        onClose(self)
    }

    public func pinCurrentImage() {
        if case .editingText = store.state.interaction {
            store.send(.finishTextEditing)
        }
        guard let rendered = store.renderOutputImage() else {
            store.showToast("Failed to render image", symbol: "exclamationmark.triangle")
            return
        }
        onPinImage(rendered, store.backingScale, store.sourceName)
        store.showToast("Pinned Floating Window", symbol: "pin.fill")
    }

    @objc public func undo(_ sender: Any?) {
        store.send(.undo)
    }

    @objc public func redo(_ sender: Any?) {
        store.send(.redo)
    }

    @objc public func copy(_ sender: Any?) {
        store.copyToClipboard()
    }

    @objc public func saveDocument(_ sender: Any?) {
        store.quickSave()
    }

    @objc public func saveDocumentAs(_ sender: Any?) {
        store.exportWithPanel(from: window)
    }

    @objc public func duplicate(_ sender: Any?) {
        store.send(.duplicateSelected)
    }

    @objc public func zoomToFit(_ sender: Any?) {
        store.zoomToFit(viewportSize: viewportSize)
    }

    @objc public func zoomToActualSize(_ sender: Any?) {
        store.zoomToActualSize(viewportSize: viewportSize)
    }

    @objc public func zoomIn(_ sender: Any?) {
        store.zoomIn(viewportSize: viewportSize)
    }

    @objc public func zoomOut(_ sender: Any?) {
        store.zoomOut(viewportSize: viewportSize)
    }

    @objc public func toggleInspector(_ sender: Any?) {
        withAnimation(.easeInOut(duration: 0.16)) {
            store.isInspectorVisible.toggle()
        }
    }

    private func installShortcutMonitor() {
        removeShortcutMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyEvent(event)
        }
    }

    private func removeShortcutMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> NSEvent? {
        guard let window = self.window, window.isKeyWindow else {
            return event
        }

        let isEditingTextField = window.firstResponder is NSTextView
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if flags == [.command] {
            switch chars {
            case "z":
                if isEditingTextField { return event }
                store.send(.undo)
                return nil
            case "c":
                if isEditingTextField { return event }
                store.copyToClipboard()
                return nil
            case "s":
                store.quickSave()
                return nil
            case "d":
                if isEditingTextField { return event }
                store.send(.duplicateSelected)
                return nil
            case "p":
                pinCurrentImage()
                return nil
            case "0":
                store.zoomToFit(viewportSize: viewportSize)
                return nil
            case "1":
                store.zoomToActualSize(viewportSize: viewportSize)
                return nil
            case "=", "+":
                store.zoomIn(viewportSize: viewportSize)
                return nil
            case "-":
                store.zoomOut(viewportSize: viewportSize)
                return nil
            case "\\":
                withAnimation(.easeInOut(duration: 0.16)) {
                    store.isInspectorVisible.toggle()
                }
                return nil
            default:
                break
            }
        } else if flags == [.command, .shift] {
            switch chars {
            case "z":
                if isEditingTextField { return event }
                store.send(.redo)
                return nil
            case "s":
                store.exportWithPanel(from: window)
                return nil
            default:
                break
            }
        }

        return event
    }

    private static func preferredWindowFrame(imageSize: CGSize) -> NSRect {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let minWidth: CGFloat = 920
        let minHeight: CGFloat = 620
        let maxWidth = max(minWidth, (visible.width * 0.88).rounded())
        let maxHeight = max(minHeight, (visible.height * 0.88).rounded())

        let desiredWidth = imageSize.width + 264 + 120
        let desiredHeight = imageSize.height + 48 + 120

        let width = min(maxWidth, max(minWidth, desiredWidth.rounded()))
        let height = min(maxHeight, max(minHeight, desiredHeight.rounded()))

        let originX = (visible.midX - width * 0.5).rounded()
        let originY = (visible.midY - height * 0.5).rounded()
        return NSRect(x: originX, y: originY, width: width, height: height)
    }
}

private struct EditorRootView: View {
    @ObservedObject var store: EditorStore
    let onViewportSizeChange: @MainActor (CGSize) -> Void
    let onExport: () -> Void
    let onPin: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var currentViewportSize: CGSize = CGSize(width: 900, height: 600)

    var body: some View {
        VStack(spacing: 0) {
            EditorToolbarView(
                store: store,
                viewportSize: currentViewportSize,
                onExport: onExport,
                onPin: onPin
            )

            HStack(spacing: 0) {
                ZStack {
                    CanvasViewRepresentable(store: store) { size in
                        currentViewportSize = size
                        onViewportSizeChange(size)
                    }

                    // Bottom-left floating zoom HUD
                    VStack {
                        Spacer()
                        HStack {
                            floatingZoomHUD
                                .padding(.leading, 14)
                                .padding(.bottom, 14)
                            Spacer()
                        }
                    }

                    if store.state.activeTool == .crop {
                        VStack {
                            Spacer()
                            cropActionBar
                                .padding(.bottom, 18)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if let toast = store.toastMessage {
                        VStack {
                            Spacer()
                            HStack(spacing: 8) {
                                Image(systemName: toast.symbol)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(StudioTheme.brandAccent)
                                Text(toast.message)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.primary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8.5)
                            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(StudioTheme.subtleBorder(for: colorScheme), lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(colorScheme == .dark ? 0.42 : 0.16), radius: 16, y: 6)
                            .padding(.bottom, store.state.activeTool == .crop ? 70 : 18)
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }
                }
                .animation(.spring(response: 0.24, dampingFraction: 0.86), value: store.toastMessage?.id)
                .animation(.spring(response: 0.26, dampingFraction: 0.88), value: store.state.activeTool == .crop)

                if store.isInspectorVisible {
                    InspectorPanelView(store: store)
                        .transition(.move(edge: .trailing))
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private var floatingZoomHUD: some View {
        HStack(spacing: 1) {
            StudioIconButton(
                symbol: "minus",
                helpText: "Zoom Out (⌘-)",
                size: 24,
                iconSize: 10
            ) {
                store.zoomOut(viewportSize: currentViewportSize)
            }

            Button {
                store.zoomToFit(viewportSize: currentViewportSize)
            } label: {
                Text("\(store.zoomPercentage)%")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.9))
                    .frame(minWidth: 40, minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Zoom to Fit (⌘0)")

            StudioIconButton(
                symbol: "plus",
                helpText: "Zoom In (⌘+)",
                size: 24,
                iconSize: 10
            ) {
                store.zoomIn(viewportSize: currentViewportSize)
            }

            Rectangle()
                .fill(StudioTheme.hairline(for: colorScheme))
                .frame(width: 1, height: 14)
                .padding(.horizontal, 2)

            Button {
                store.zoomToActualSize(viewportSize: currentViewportSize)
            } label: {
                Text("1:1")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .frame(height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Actual Size (⌘1)")
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(StudioTheme.subtleBorder(for: colorScheme), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.34 : 0.12), radius: 12, y: 4)
    }

    private var cropActionBar: some View {
        CropActionBarView(
            onReset: { store.send(.resetCrop) },
            onCancel: { store.send(.cancelCrop) },
            onApply: {
                store.send(.applyCrop)
                store.zoomToFit(viewportSize: currentViewportSize)
            }
        )
    }
}

private struct CropActionBarView: View {
    let onReset: () -> Void
    let onCancel: () -> Void
    let onApply: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoverReset = false
    @State private var hoverCancel = false
    @State private var hoverApply = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onReset) {
                Text("Reset")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.88))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule(style: .continuous)
                            .fill(hoverReset ? Color.primary.opacity(0.11) : Color.primary.opacity(0.06))
                    )
            }
            .buttonStyle(.plain)
            .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { hoverReset = hovering } }

            Button(action: onCancel) {
                HStack(spacing: 5) {
                    Text("Cancel")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.88))
                    KeycapBadge("Esc")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(hoverCancel ? Color.primary.opacity(0.11) : Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { hoverCancel = hovering } }

            Button(action: onApply) {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                    Text("Apply Crop")
                        .font(.system(size: 11.5, weight: .semibold))
                    KeycapBadge("↵", inverted: true)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(hoverApply ? StudioTheme.brandAccentHover : StudioTheme.brandAccent)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                )
            }
            .buttonStyle(.plain)
            .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { hoverApply = hovering } }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(StudioTheme.subtleBorder(for: colorScheme), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.44 : 0.18), radius: 18, y: 6)
    }
}
