import AppKit
import CoreGraphics
import CropmarkCore
import Foundation
import SwiftUI

public struct ToastItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let message: String
    public let symbol: String

    public init(id: UUID = UUID(), message: String, symbol: String) {
        self.id = id
        self.message = message
        self.symbol = symbol
    }
}

@MainActor
public final class EditorStore: ObservableObject {
    public let sourceImage: CGImage
    public let sourceName: String

    @Published public private(set) var state: EditorState
    @Published public var viewport: CanvasViewport
    @Published public var isInspectorVisible: Bool = true
    @Published public var toastMessage: ToastItem?
    @Published public private(set) var isRecognizingText: Bool = false

    private var toastClearTask: Task<Void, Never>?

    public init(
        sourceImage: CGImage,
        backingScale: CGFloat = 2.0,
        sourceName: String = "Screenshot",
        initialDocument: CanvasDocument? = nil
    ) {
        self.sourceImage = sourceImage
        self.sourceName = sourceName

        let doc = initialDocument ?? CanvasDocument(
            sourceSize: ImageSize(width: CGFloat(sourceImage.width), height: CGFloat(sourceImage.height)),
            backingScale: max(1.0, backingScale)
        )
        self.state = EditorState(document: doc)
        self.viewport = CanvasViewport(zoom: 1.0, panOffset: .zero)
    }

    public var document: CanvasDocument {
        state.document
    }

    public var displayDocument: CanvasDocument {
        state.displayDocument
    }

    public var backingScale: CGFloat {
        max(1.0, state.document.backingScale)
    }

    public var canUndo: Bool {
        state.history.canUndo
    }

    public var canRedo: Bool {
        state.history.canRedo
    }

    public var activeCanvasSize: ImageSize {
        if state.activeTool == .crop {
            return state.document.sourceSize
        }
        return state.document.outputSize
    }

    public var zoomPercentage: Int {
        max(1, Int((viewport.zoom * 100.0).rounded()))
    }

    public func send(_ action: EditorAction) {
        let previousSize = activeCanvasSize
        let nextState = EditorReducer.reduce(state: state, action: action)
        state = nextState
        let updatedSize = activeCanvasSize

        // Keep the canvas visually centered when backdrop padding or aspect ratio changes smoothly.
        if previousSize != updatedSize {
            let dx = (previousSize.width - updatedSize.width) * 0.5 * viewport.zoom
            let dy = (previousSize.height - updatedSize.height) * 0.5 * viewport.zoom
            viewport = viewport.panned(by: CGPoint(x: dx, y: dy))
        }
    }

    public func beginEditingText(id: UUID) {
        guard let annotation = state.document.annotations.first(where: { $0.id == id }),
              case .text = annotation.kind else {
            return
        }
        send(.selectAnnotation(id))
        var next = state
        next.interaction = .editingText(id: id)
        state = next
    }

    public func setTextBackgroundPill(_ enabled: Bool) {
        guard let id = state.selectedAnnotationID,
              let idx = state.document.annotations.firstIndex(where: { $0.id == id }),
              case let .text(origin, text, maxWidth, currentPill) = state.document.annotations[idx].kind,
              currentPill != enabled else {
            return
        }
        var doc = state.document
        doc.annotations[idx].kind = .text(
            origin: origin,
            text: text,
            maxWidth: maxWidth,
            backgroundPill: enabled
        )
        var next = state
        next.history.push(doc)
        state = next
    }

    public func setHasShadow(_ hasShadow: Bool) {
        var style = state.activeStyle
        style.hasShadow = hasShadow
        send(.updateStyle(style))
    }

    public func renderOutputImage(scale: CGFloat = 1.0) -> CGImage? {
        DocumentRenderer.render(
            document: state.document,
            sourceImage: sourceImage,
            scale: scale
        )
    }

    public func showToast(_ message: String, symbol: String) {
        toastClearTask?.cancel()
        let item = ToastItem(message: message, symbol: symbol)
        toastMessage = item
        toastClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled, let self, self.toastMessage?.id == item.id else {
                return
            }
            withAnimation(.easeOut(duration: 0.2)) {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - Output Actions

    @discardableResult
    public func copyToClipboard() -> Bool {
        if case .editingText = state.interaction {
            send(.finishTextEditing)
        }
        guard let rendered = renderOutputImage() else {
            showToast("Failed to render image", symbol: "exclamationmark.triangle")
            return false
        }
        let ok = ClipboardService.copyImage(rendered, backingScale: backingScale)
        if ok {
            showToast("Copied to Clipboard", symbol: "checkmark.circle.fill")
        } else {
            showToast("Copy Failed", symbol: "exclamationmark.triangle")
        }
        return ok
    }

    @discardableResult
    public func quickSave() -> URL? {
        if case .editingText = state.interaction {
            send(.finishTextEditing)
        }
        guard let rendered = renderOutputImage() else {
            showToast("Failed to render image", symbol: "exclamationmark.triangle")
            return nil
        }
        do {
            let url = try FileExportService.quickSave(rendered, backingScale: backingScale)
            showToast("Saved \(url.lastPathComponent)", symbol: "checkmark.circle.fill")
            return url
        } catch {
            showToast(error.localizedDescription, symbol: "exclamationmark.triangle")
            return nil
        }
    }

    @discardableResult
    public func exportWithPanel(from window: NSWindow?) -> URL? {
        if case .editingText = state.interaction {
            send(.finishTextEditing)
        }
        guard let rendered = renderOutputImage() else {
            showToast("Failed to render image", symbol: "exclamationmark.triangle")
            return nil
        }
        if let url = FileExportService.exportWithSavePanel(rendered, backingScale: backingScale, from: window) {
            showToast("Exported \(url.lastPathComponent)", symbol: "square.and.arrow.up")
            return url
        }
        return nil
    }

    public func runOCRCopy() {
        guard !isRecognizingText else { return }
        if case .editingText = state.interaction {
            send(.finishTextEditing)
        }
        let cropped = DocumentRenderer.cropImage(sourceImage, cropRect: state.document.effectiveCropRect)
        isRecognizingText = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isRecognizingText = false }
            do {
                let text = try await TextRecognizer.recognizeText(in: cropped)
                ClipboardService.copyText(text)
                let lineCount = text.split(separator: "\n").count
                let suffix = lineCount == 1 ? "1 line" : "\(lineCount) lines"
                self.showToast("Copied Text (\(suffix))", symbol: "doc.text.viewfinder")
            } catch {
                self.showToast(error.localizedDescription, symbol: "text.magnifyingglass")
            }
        }
    }

    public func createDragFileURL() -> URL? {
        guard let rendered = renderOutputImage() else {
            return nil
        }
        return FileExportService.writeTempDragFile(rendered, backingScale: backingScale)
    }

    // MARK: - Viewport Navigation

    public func zoomIn(viewportSize: CGSize? = nil) {
        let anchor = viewportSize.map { CGPoint(x: $0.width * 0.5, y: $0.height * 0.5) }
            ?? canvasCenterInView()
        viewport = viewport.zoomedAround(viewPoint: anchor, factor: 1.25)
    }

    public func zoomOut(viewportSize: CGSize? = nil) {
        let anchor = viewportSize.map { CGPoint(x: $0.width * 0.5, y: $0.height * 0.5) }
            ?? canvasCenterInView()
        viewport = viewport.zoomedAround(viewPoint: anchor, factor: 0.8)
    }

    public func zoomToFit(viewportSize: CGSize, margin: CGFloat = 40) {
        guard viewportSize.width > 20, viewportSize.height > 20 else { return }
        let fitted = CanvasViewport.fitted(
            canvasSize: activeCanvasSize,
            viewportSize: viewportSize,
            margin: margin
        )
        // Avoid upscaling small screenshots above 100% on initial fit.
        let clampedScale = min(1.0, fitted.zoom)
        let canvas = activeCanvasSize
        let offset = CGPoint(
            x: (viewportSize.width - canvas.width * clampedScale) * 0.5,
            y: (viewportSize.height - canvas.height * clampedScale) * 0.5
        )
        viewport = CanvasViewport(zoom: clampedScale, panOffset: offset)
    }

    public func zoomToActualSize(viewportSize: CGSize) {
        guard viewportSize.width > 20, viewportSize.height > 20 else { return }
        let actualScale = 1.0 / backingScale
        let canvas = activeCanvasSize
        let offset = CGPoint(
            x: (viewportSize.width - canvas.width * actualScale) * 0.5,
            y: (viewportSize.height - canvas.height * actualScale) * 0.5
        )
        viewport = CanvasViewport(zoom: actualScale, panOffset: offset)
    }

    private func canvasCenterInView() -> CGPoint {
        let canvas = activeCanvasSize
        return viewport.canvasToView(ImagePoint(x: canvas.width * 0.5, y: canvas.height * 0.5))
    }
}
