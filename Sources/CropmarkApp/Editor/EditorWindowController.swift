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
        window.title = "Cropmark — \(sourceName)"
        window.titlebarAppearsTransparent = false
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

    // MARK: - Responder Actions (standard macOS Main Menu integration)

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

    // MARK: - Keyboard Shortcut Monitor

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

        // Never hijack standard text editing shortcuts when user is typing inside inline text editor.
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

    // MARK: - Window Sizing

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

// MARK: - SwiftUI Root Layout

private struct EditorRootView: View {
    @ObservedObject var store: EditorStore
    let onViewportSizeChange: @MainActor (CGSize) -> Void
    let onExport: () -> Void
    let onPin: () -> Void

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

                    // Floating inline Crop Action bar
                    if store.state.activeTool == .crop {
                        VStack {
                            Spacer()
                            cropActionBar
                                .padding(.bottom, 20)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // Floating glass Toast HUD
                    if let toast = store.toastMessage {
                        VStack {
                            Spacer()
                            HStack(spacing: 8) {
                                Image(systemName: toast.symbol)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                Text(toast.message)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.primary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
                            .padding(.bottom, store.state.activeTool == .crop ? 72 : 20)
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }
                }
                .animation(.easeOut(duration: 0.16), value: store.toastMessage?.id)
                .animation(.easeOut(duration: 0.16), value: store.state.activeTool == .crop)

                if store.isInspectorVisible {
                    InspectorPanelView(store: store)
                        .transition(.move(edge: .trailing))
                }
            }
        }
    }

    private var cropActionBar: some View {
        HStack(spacing: 8) {
            Button {
                store.send(.resetCrop)
            } label: {
                Text("Reset")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.08))
            )

            Button {
                store.send(.cancelCrop)
            } label: {
                Text("Cancel (Esc)")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.08))
            )

            Button {
                store.send(.applyCrop)
                store.zoomToFit(viewportSize: currentViewportSize)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                    Text("Apply Crop (↵)")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.accentColor)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 16, y: 6)
    }
}
