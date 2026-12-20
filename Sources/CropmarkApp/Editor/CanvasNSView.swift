import AppKit
import Carbon.HIToolbox
import Combine
import CoreGraphics
import CropmarkCore
import Foundation
import SwiftUI

@MainActor
public final class CanvasNSView: NSView, NSTextFieldDelegate {
    private let store: EditorStore
    private let onViewportSizeChange: @MainActor (CGSize) -> Void

    private var cancellables: Set<AnyCancellable> = []
    private var trackingAreaRef: NSTrackingArea?
    private var hasPerformedInitialFit = false
    private var lastBoundsSize: CGSize = .zero

    private var isSpacePressed = false
    private var isPanning = false
    private var panStartOffset: CGPoint = .zero
    private var panDragStart: CGPoint = .zero
    private var lastMouseViewPoint: CGPoint = .zero

    private var inlineTextField: NSTextField?
    private var editingTextAnnotationID: UUID?
    private var isCommittingInlineText = false

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }

    public init(
        store: EditorStore,
        onViewportSizeChange: @escaping @MainActor (CGSize) -> Void
    ) {
        self.store = store
        self.onViewportSizeChange = onViewportSizeChange
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        subscribeToStore()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func subscribeToStore() {
        store.$state
            .sink { [weak self] newState in
                self?.syncInlineTextEditor(for: newState)
                self?.needsDisplay = true
                self?.updateCursorForCurrentPosition()
            }
            .store(in: &cancellables)

        store.$viewport
            .sink { [weak self] _ in
                self?.repositionInlineTextField()
                self?.needsDisplay = true
            }
            .store(in: &cancellables)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        window?.makeFirstResponder(self)
    }

    public override func layout() {
        super.layout()
        guard bounds.width > 20, bounds.height > 20 else { return }

        if bounds.size != lastBoundsSize {
            let oldSize = lastBoundsSize
            lastBoundsSize = bounds.size
            onViewportSizeChange(bounds.size)

            if !hasPerformedInitialFit {
                hasPerformedInitialFit = true
                store.zoomToFit(viewportSize: bounds.size)
            } else if oldSize.width > 0, oldSize.height > 0 {
                let dx = (bounds.width - oldSize.width) * 0.5
                let dy = (bounds.height - oldSize.height) * 0.5
                store.viewport = store.viewport.panned(by: CGPoint(x: dx, y: dy))
            }
        }
        repositionInlineTextField()
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    public override func cursorUpdate(with event: NSEvent) {
        updateCursorForCurrentPosition()
    }

    public override func becomeFirstResponder() -> Bool {
        true
    }

    private func viewPoint(from event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    private func imagePoint(from viewPoint: CGPoint) -> ImagePoint {
        if store.state.activeTool == .crop {
            return store.viewport.viewToCanvas(viewPoint)
        }
        return store.viewport.viewToImage(viewPoint, layout: store.document.outputLayout)
    }

    private func viewPoint(fromImagePoint pt: ImagePoint) -> CGPoint {
        if store.state.activeTool == .crop {
            return store.viewport.canvasToView(pt)
        }
        return store.viewport.imageToView(pt, layout: store.document.outputLayout)
    }

    private func viewRect(fromImageRect rect: ImageRect) -> CGRect {
        let norm = rect.normalized
        let topLeft = viewPoint(fromImagePoint: norm.origin)
        let zoom = store.viewport.zoom
        return CGRect(
            x: topLeft.x,
            y: topLeft.y,
            width: norm.width * zoom,
            height: norm.height * zoom
        )
    }

    private var imageHitTolerance: CGFloat {
        max(6.0, 11.0 / max(0.1, store.viewport.zoom))
    }

    public override func mouseMoved(with event: NSEvent) {
        lastMouseViewPoint = viewPoint(from: event)
        updateCursorForCurrentPosition()
    }

    public override func mouseDown(with event: NSEvent) {
        let local = viewPoint(from: event)
        lastMouseViewPoint = local

        if editingTextAnnotationID != nil {
            commitInlineTextEditing()
        }
        window?.makeFirstResponder(self)

        if isSpacePressed {
            startPan(at: local)
            return
        }

        let imgPt = imagePoint(from: local)
        let shift = event.modifierFlags.contains(.shift)

        if event.clickCount == 2, store.state.activeTool != .crop {
            let hit = HitTester.hitTest(
                document: store.document,
                selectedID: store.state.selectedAnnotationID,
                at: imgPt,
                tolerance: imageHitTolerance
            )
            if case let .annotation(id) = hit,
               let ann = store.document.annotations.first(where: { $0.id == id }),
               case .text = ann.kind {
                store.beginEditingText(id: id)
                return
            }
        }

        store.send(.pointerDown(point: imgPt, shiftPressed: shift, tolerance: imageHitTolerance))
    }

    public override func mouseDragged(with event: NSEvent) {
        let local = viewPoint(from: event)
        lastMouseViewPoint = local

        if isPanning {
            let delta = CGPoint(x: local.x - panDragStart.x, y: local.y - panDragStart.y)
            store.viewport = CanvasViewport(
                zoom: store.viewport.zoom,
                panOffset: CGPoint(x: panStartOffset.x + delta.x, y: panStartOffset.y + delta.y)
            )
            return
        }

        let imgPt = imagePoint(from: local)
        let shift = event.modifierFlags.contains(.shift)
        store.send(.pointerDragged(point: imgPt, shiftPressed: shift))
    }

    public override func mouseUp(with event: NSEvent) {
        let local = viewPoint(from: event)
        lastMouseViewPoint = local

        if isPanning {
            isPanning = false
            updateCursorForCurrentPosition()
            return
        }

        let imgPt = imagePoint(from: local)
        let shift = event.modifierFlags.contains(.shift)
        store.send(.pointerUp(point: imgPt, shiftPressed: shift))
    }

    public override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 {
            let local = viewPoint(from: event)
            lastMouseViewPoint = local
            startPan(at: local)
            return
        }
        super.otherMouseDown(with: event)
    }

    public override func otherMouseDragged(with event: NSEvent) {
        if isPanning {
            let local = viewPoint(from: event)
            let delta = CGPoint(x: local.x - panDragStart.x, y: local.y - panDragStart.y)
            store.viewport = CanvasViewport(
                zoom: store.viewport.zoom,
                panOffset: CGPoint(x: panStartOffset.x + delta.x, y: panStartOffset.y + delta.y)
            )
            return
        }
        super.otherMouseDragged(with: event)
    }

    public override func otherMouseUp(with event: NSEvent) {
        if isPanning {
            isPanning = false
            updateCursorForCurrentPosition()
            return
        }
        super.otherMouseUp(with: event)
    }

    public override func scrollWheel(with event: NSEvent) {
        let local = viewPoint(from: event)
        lastMouseViewPoint = local

        if event.modifierFlags.contains(.command) {
            let delta = event.hasPreciseScrollingDeltas
                ? event.scrollingDeltaY * 0.006
                : event.scrollingDeltaY * 0.06
            let factor = max(0.5, min(2.0, exp(delta)))
            store.viewport = store.viewport.zoomedAround(viewPoint: local, factor: factor)
            return
        }

        let dx = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaX * 14
        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 14
        store.viewport = store.viewport.panned(by: CGPoint(x: dx, y: dy))
    }

    public override func magnify(with event: NSEvent) {
        let local = viewPoint(from: event)
        lastMouseViewPoint = local
        let factor = max(0.5, min(2.0, 1.0 + event.magnification))
        store.viewport = store.viewport.zoomedAround(viewPoint: local, factor: factor)
    }

    private func startPan(at viewPoint: CGPoint) {
        isPanning = true
        panStartOffset = store.viewport.panOffset
        panDragStart = viewPoint
        NSCursor.closedHand.set()
    }

    public override func keyDown(with event: NSEvent) {
        guard editingTextAnnotationID == nil else {
            super.keyDown(with: event)
            return
        }

        let modifiers = event.modifierFlags.intersection([.command, .control, .option])

        switch Int(event.keyCode) {
        case Int(kVK_Space):
            if !event.isARepeat, modifiers.isEmpty {
                isSpacePressed = true
                updateCursorForCurrentPosition()
            }
            return

        case Int(kVK_Delete), Int(kVK_ForwardDelete):
            if modifiers.isEmpty, store.state.selectedAnnotationID != nil {
                store.send(.deleteSelected)
                return
            }

        case Int(kVK_Return), Int(kVK_ANSI_KeypadEnter):
            if modifiers.isEmpty, store.state.activeTool == .crop {
                store.send(.applyCrop)
                store.zoomToFit(viewportSize: bounds.size)
                return
            }

        case Int(kVK_Escape):
            handleEscape()
            return

        case Int(kVK_LeftArrow):
            if modifiers.isEmpty, store.state.selectedAnnotationID != nil {
                let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
                store.send(.nudgeSelected(dx: -step, dy: 0))
                return
            }
        case Int(kVK_RightArrow):
            if modifiers.isEmpty, store.state.selectedAnnotationID != nil {
                let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
                store.send(.nudgeSelected(dx: step, dy: 0))
                return
            }
        case Int(kVK_DownArrow):
            if modifiers.isEmpty, store.state.selectedAnnotationID != nil {
                let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
                store.send(.nudgeSelected(dx: 0, dy: step))
                return
            }
        case Int(kVK_UpArrow):
            if modifiers.isEmpty, store.state.selectedAnnotationID != nil {
                let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
                store.send(.nudgeSelected(dx: 0, dy: -step))
                return
            }

        default:
            break
        }

        if modifiers.isEmpty,
           let chars = event.charactersIgnoringModifiers,
           chars.count == 1,
           let ch = chars.first,
           let tool = EditorTool.fromShortcut(ch) {
            store.send(.selectTool(tool))
            if tool == .crop {
                store.zoomToFit(viewportSize: bounds.size)
            }
            return
        }

        super.keyDown(with: event)
    }

    public override func keyUp(with event: NSEvent) {
        if Int(event.keyCode) == Int(kVK_Space) {
            isSpacePressed = false
            isPanning = false
            updateCursorForCurrentPosition()
            return
        }
        super.keyUp(with: event)
    }

    public override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        updateCursorForCurrentPosition()
    }

    private func handleEscape() {
        if store.state.activeTool == .crop {
            store.send(.cancelCrop)
            return
        }
        if editingTextAnnotationID != nil {
            commitInlineTextEditing()
            return
        }
        if store.state.interaction != .idle {
            store.send(.cancelInteraction)
            return
        }
        if store.state.selectedAnnotationID != nil {
            store.send(.selectAnnotation(nil))
        }
    }

    private func updateCursorForCurrentPosition() {
        guard window?.isKeyWindow == true else { return }
        if isPanning {
            NSCursor.closedHand.set()
            return
        }
        if isSpacePressed {
            NSCursor.openHand.set()
            return
        }

        let imgPt = imagePoint(from: lastMouseViewPoint)

        switch store.state.activeTool {
        case .select:
            let hit = HitTester.hitTest(
                document: store.document,
                selectedID: store.state.selectedAnnotationID,
                at: imgPt,
                tolerance: imageHitTolerance
            )
            switch hit {
            case let .handle(_, handle):
                cursor(for: handle).set()
            case .arrowEndpoint, .annotation:
                NSCursor.pointingHand.set()
            case .none:
                NSCursor.arrow.set()
            }

        case .crop:
            let boundsRect = store.document.sourceBounds
            let currentCrop = (store.state.draftCropRect ?? store.document.effectiveCropRect)
                .normalized
                .clamped(to: boundsRect)
            let handleTol = max(12.0, imageHitTolerance)
            for handle in ResizeHandle.allCases {
                if currentCrop.handlePoint(for: handle).distance(to: imgPt) <= handleTol {
                    cursor(for: handle).set()
                    return
                }
            }
            if currentCrop.contains(imgPt) {
                NSCursor.openHand.set()
            } else {
                NSCursor.crosshair.set()
            }

        case .text:
            NSCursor.iBeam.set()

        case .arrow, .rectangle, .ellipse, .highlight, .pen, .stepBadge, .redact:
            NSCursor.crosshair.set()
        }
    }

    private func cursor(for handle: ResizeHandle) -> NSCursor {
        switch handle {
        case .left, .right:
            return .resizeLeftRight
        case .top, .bottom:
            return .resizeUpDown
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            return .crosshair
        }
    }

    private func syncInlineTextEditor(for state: EditorState) {
        if case let .editingText(id) = state.interaction {
            if editingTextAnnotationID != id {
                beginInlineTextField(for: id)
            } else {
                repositionInlineTextField()
            }
        } else if editingTextAnnotationID != nil {
            removeInlineTextField()
        }
    }

    private func beginInlineTextField(for id: UUID) {
        removeInlineTextField()
        guard let annotation = store.document.annotations.first(where: { $0.id == id }),
              case let .text(_, currentText, _, _) = annotation.kind else {
            return
        }

        let field = NSTextField(string: currentText)
        field.delegate = self
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = true
        field.focusRingType = .none
        field.placeholderString = "Type text…"
        field.lineBreakMode = .byWordWrapping
        field.usesSingleLineMode = false
        field.wantsLayer = true

        editingTextAnnotationID = id
        inlineTextField = field
        addSubview(field)
        styleAndSizeInlineTextField(field, annotation: annotation)

        window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: currentText.count, length: 0)
    }

    private func repositionInlineTextField() {
        guard let field = inlineTextField,
              let id = editingTextAnnotationID,
              let annotation = store.document.annotations.first(where: { $0.id == id }) else {
            return
        }
        styleAndSizeInlineTextField(field, annotation: annotation)
    }

    private func styleAndSizeInlineTextField(_ field: NSTextField, annotation: Annotation) {
        guard case let .text(origin, _, maxWidth, backgroundPill) = annotation.kind else { return }

        let zoom = store.viewport.zoom
        let style = annotation.style
        let scaledFontSize = max(10, style.fontSize * zoom)
        let font = NSFont.systemFont(ofSize: scaledFontSize, weight: .medium)
        field.font = font

        let liveText = field.stringValue
        let measured = Annotation.measureTextSize(
            text: liveText.isEmpty ? "Type text…" : liveText,
            fontSize: style.fontSize,
            maxWidth: maxWidth,
            backgroundPill: backgroundPill
        )
        let topLeft = viewPoint(fromImagePoint: origin)
        let viewW = max(120, measured.width * zoom + 20)
        let viewH = max(scaledFontSize * 1.55, measured.height * zoom + 8)
        field.frame = CGRect(x: topLeft.x, y: topLeft.y, width: viewW, height: viewH)

        if backgroundPill {
            let pillColor = (style.fillColor ?? style.strokeColor).withAlpha(0.95)
            field.backgroundColor = NSColor(cgColor: pillColor.cgColor) ?? .systemRed
            field.textColor = contrastingNSColor(for: pillColor)
            field.layer?.cornerRadius = min(max(4, style.cornerRadius * zoom), viewH * 0.45)
            field.layer?.borderWidth = 1.5
            field.layer?.borderColor = NSColor.white.withAlphaComponent(0.65).cgColor
        } else {
            field.backgroundColor = NSColor.black.withAlphaComponent(0.35)
            field.textColor = NSColor(cgColor: style.strokeColor.cgColor) ?? .white
            field.layer?.cornerRadius = 6
            field.layer?.borderWidth = 1.5
            field.layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
    }

    private func commitInlineTextEditing() {
        guard !isCommittingInlineText,
              let id = editingTextAnnotationID,
              let field = inlineTextField else {
            return
        }
        isCommittingInlineText = true
        defer { isCommittingInlineText = false }

        let newText = field.stringValue
        removeInlineTextField()
        store.send(.updateText(id: id, text: newText))
        store.send(.finishTextEditing)
        window?.makeFirstResponder(self)
    }

    private func removeInlineTextField() {
        inlineTextField?.delegate = nil
        inlineTextField?.removeFromSuperview()
        inlineTextField = nil
        editingTextAnnotationID = nil
    }

    public func controlTextDidChange(_ obj: Notification) {
        repositionInlineTextField()
    }

    public func controlTextDidEndEditing(_ obj: Notification) {
        commitInlineTextEditing()
    }

    public func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertNewlineIgnoringFieldEditor(nil)
                repositionInlineTextField()
                return true
            }
            commitInlineTextEditing()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            commitInlineTextEditing()
            return true
        }
        return false
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }

        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        let workspaceColor = isDark
            ? CGColor(red: 0.082, green: 0.086, blue: 0.094, alpha: 1.0)
            : CGColor(red: 0.925, green: 0.933, blue: 0.945, alpha: 1.0)
        context.setFillColor(workspaceColor)
        context.fill(bounds)

        drawWorkspaceDotGrid(isDark: isDark, into: context)

        let canvasSize = store.activeCanvasSize
        let canvasViewRect = store.viewport.canvasRectToView(ImageRect(origin: .zero, size: canvasSize))

        let showCheckerboard = store.state.activeTool == .crop || !store.document.backdrop.isEnabled
        drawArtboardBackdrop(in: canvasViewRect, isDark: isDark, showCheckerboard: showCheckerboard, into: context)

        context.saveGState()
        context.translateBy(x: store.viewport.panOffset.x, y: store.viewport.panOffset.y)
        context.scaleBy(x: store.viewport.zoom, y: store.viewport.zoom)

        if store.state.activeTool == .crop {
            let sourceRect = CGRect(origin: .zero, size: store.document.sourceSize.cgSize)
            DocumentRenderer.drawImageUpright(store.sourceImage, in: sourceRect, into: context)
            let existingCrop = store.document.effectiveCropRect
            let croppedPreview = DocumentRenderer.cropImage(store.sourceImage, cropRect: existingCrop)
            DocumentRenderer.drawAnnotations(
                store.document.annotations,
                inScreenshotFrame: existingCrop,
                croppedImage: croppedPreview,
                clipRadius: 0,
                into: context
            )
        } else {
            var renderDoc = store.state.displayDocument
            if let editingID = editingTextAnnotationID {
                renderDoc.annotations.removeAll { $0.id == editingID }
            }
            DocumentRenderer.draw(document: renderDoc, sourceImage: store.sourceImage, into: context)
        }

        context.restoreGState()

        if store.state.activeTool == .crop {
            drawCropOverlay(inSourceViewRect: canvasViewRect, into: context)
        } else if let selected = store.state.selectedAnnotation, selected.id != editingTextAnnotationID {
            drawSelectionChrome(for: selected, into: context)
        }
    }

    private func drawWorkspaceDotGrid(isDark: Bool, into context: CGContext) {
        let spacing: CGFloat = 24
        let dotDiameter: CGFloat = 1.25
        let dotRadius = dotDiameter * 0.5
        let dotColor = isDark
            ? CGColor(red: 1, green: 1, blue: 1, alpha: 0.06)
            : CGColor(red: 0, green: 0, blue: 0, alpha: 0.065)

        context.saveGState()
        context.setFillColor(dotColor)
        let startX = spacing * 0.5
        let startY = spacing * 0.5
        var y = startY
        while y < bounds.maxY {
            var x = startX
            while x < bounds.maxX {
                context.fillEllipse(in: CGRect(x: x - dotRadius, y: y - dotRadius, width: dotDiameter, height: dotDiameter))
                x += spacing
            }
            y += spacing
        }
        context.restoreGState()
    }

    private func drawArtboardBackdrop(in rect: CGRect, isDark: Bool, showCheckerboard: Bool, into context: CGContext) {
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -8),
            blur: 32,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: isDark ? 0.52 : 0.16)
        )
        context.setFillColor(isDark
            ? CGColor(red: 0.11, green: 0.115, blue: 0.13, alpha: 1.0)
            : CGColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0))
        context.fill(rect)
        context.restoreGState()

        if showCheckerboard {
            context.saveGState()
            context.clip(to: rect)
            let tile: CGFloat = 10
            let lightTile = isDark
                ? CGColor(red: 0.155, green: 0.160, blue: 0.175, alpha: 1.0)
                : CGColor(red: 0.965, green: 0.968, blue: 0.976, alpha: 1.0)
            let darkTile = isDark
                ? CGColor(red: 0.120, green: 0.125, blue: 0.138, alpha: 1.0)
                : CGColor(red: 0.902, green: 0.908, blue: 0.922, alpha: 1.0)

            context.setFillColor(lightTile)
            context.fill(rect)

            let visible = rect.intersection(bounds)
            if !visible.isNull, !visible.isEmpty {
                let startCol = Int(floor((visible.minX - rect.minX) / tile))
                let endCol = Int(ceil((visible.maxX - rect.minX) / tile))
                let startRow = Int(floor((visible.minY - rect.minY) / tile))
                let endRow = Int(ceil((visible.maxY - rect.minY) / tile))

                context.setFillColor(darkTile)
                for row in startRow..<endRow {
                    for col in startCol..<endCol where (row + col) % 2 != 0 {
                        let cell = CGRect(
                            x: rect.minX + CGFloat(col) * tile,
                            y: rect.minY + CGFloat(row) * tile,
                            width: tile,
                            height: tile
                        )
                        context.fill(cell)
                    }
                }
            }
            context.restoreGState()
        }

        context.saveGState()
        context.setStrokeColor(isDark
            ? CGColor(red: 1, green: 1, blue: 1, alpha: 0.08)
            : CGColor(red: 0, green: 0, blue: 0, alpha: 0.09))
        context.setLineWidth(1.0)
        context.stroke(rect.insetBy(dx: -0.5, dy: -0.5))
        context.restoreGState()
    }

    private func drawSelectionChrome(for annotation: Annotation, into context: CGContext) {
        let brandCG = CGColor(red: 0.965, green: 0.302, blue: 0.247, alpha: 1.0)
        let accentCG = NSColor.controlAccentColor.cgColor

        switch annotation.kind {
        case .arrow:
            guard let startImg = annotation.arrowEndpointPoint(for: .start),
                  let endImg = annotation.arrowEndpointPoint(for: .end),
                  let controlImg = annotation.arrowEndpointPoint(for: .control) else {
                return
            }
            let startPt = viewPoint(fromImagePoint: startImg)
            let endPt = viewPoint(fromImagePoint: endImg)
            let midPt = viewPoint(fromImagePoint: controlImg)

            context.saveGState()
            context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.55))
            context.setLineWidth(1.0)
            context.setLineDash(phase: 0, lengths: [4, 4])
            context.move(to: startPt)
            context.addLine(to: midPt)
            context.addLine(to: endPt)
            context.strokePath()
            context.restoreGState()

            drawHandleCircle(at: startPt, fill: .white, stroke: accentCG, radius: 5.2, into: context)
            drawHandleCircle(at: endPt, fill: .white, stroke: accentCG, radius: 5.2, into: context)
            drawDiamondHandle(
                at: midPt,
                fill: brandCG,
                stroke: CGColor(red: 1, green: 1, blue: 1, alpha: 0.96),
                radius: 5.8,
                into: context
            )

        case .rectangle, .ellipse, .redact:
            let rect = viewRect(fromImageRect: annotation.boundingRect)
            let frameRect = rect.insetBy(dx: -1.5, dy: -1.5)
            context.saveGState()
            context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.65))
            context.setLineWidth(2.25)
            context.stroke(frameRect)
            context.setStrokeColor(accentCG)
            context.setLineWidth(1.25)
            context.stroke(frameRect)
            context.restoreGState()

            for handle in annotation.resizeHandles {
                let pt = viewPoint(fromImagePoint: annotation.boundingRect.handlePoint(for: handle))
                drawHandleCircle(at: pt, fill: .white, stroke: accentCG, radius: 4.8, into: context)
            }

        case .text, .stepBadge, .pen, .highlight:
            let rect = viewRect(fromImageRect: annotation.boundingRect).insetBy(dx: -4, dy: -4)
            let outlinePath = CGPath(roundedRect: rect, cornerWidth: 4, cornerHeight: 4, transform: nil)
            context.saveGState()
            context.addPath(outlinePath)
            context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.62))
            context.setLineWidth(2.25)
            context.strokePath()

            context.addPath(outlinePath)
            context.setStrokeColor(accentCG)
            context.setLineWidth(1.25)
            context.strokePath()
            context.restoreGState()
        }
    }

    private func drawDiamondHandle(
        at center: CGPoint,
        fill: CGColor,
        stroke: CGColor,
        radius: CGFloat,
        into context: CGContext
    ) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: center.x, y: center.y - radius))
        path.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        path.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        path.addLine(to: CGPoint(x: center.x - radius, y: center.y))
        path.closeSubpath()

        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -1),
            blur: 4,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.40)
        )
        context.addPath(path)
        context.setFillColor(fill)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.setStrokeColor(stroke)
        context.setLineWidth(1.5)
        context.strokePath()
        context.restoreGState()
    }

    private func drawHandleCircle(
        at center: CGPoint,
        fill: NSColor,
        stroke: CGColor,
        radius: CGFloat,
        into context: CGContext
    ) {
        let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -1),
            blur: 3.5,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35)
        )
        context.setFillColor(fill.cgColor)
        context.fillEllipse(in: circle)
        context.restoreGState()

        context.saveGState()
        context.setStrokeColor(stroke)
        context.setLineWidth(1.5)
        context.strokeEllipse(in: circle)
        context.restoreGState()
    }

    private func drawCropOverlay(inSourceViewRect sourceViewRect: CGRect, into context: CGContext) {
        let draftCrop = (store.state.draftCropRect ?? store.document.effectiveCropRect)
            .normalized
            .clamped(to: store.document.sourceBounds)
        let cropViewRect = viewRect(fromImageRect: draftCrop)

        let scrimPath = CGMutablePath()
        scrimPath.addRect(sourceViewRect)
        scrimPath.addRect(cropViewRect)

        context.saveGState()
        context.addPath(scrimPath)
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.54))
        context.fillPath(using: .evenOdd)
        context.restoreGState()

        if cropViewRect.width >= 36, cropViewRect.height >= 36 {
            context.saveGState()
            context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
            context.setLineWidth(0.75)
            for i in 1...2 {
                let frac = CGFloat(i) / 3.0
                let x = cropViewRect.minX + cropViewRect.width * frac
                let y = cropViewRect.minY + cropViewRect.height * frac
                context.move(to: CGPoint(x: x, y: cropViewRect.minY))
                context.addLine(to: CGPoint(x: x, y: cropViewRect.maxY))
                context.move(to: CGPoint(x: cropViewRect.minX, y: y))
                context.addLine(to: CGPoint(x: cropViewRect.maxX, y: y))
            }
            context.strokePath()
            context.restoreGState()
        }

        context.saveGState()
        context.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.5))
        context.setLineWidth(1.0)
        context.stroke(cropViewRect.insetBy(dx: -1, dy: -1))
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
        context.setLineWidth(1.5)
        context.stroke(cropViewRect)
        context.restoreGState()

        drawCropCornerMarks(around: cropViewRect, into: context)
        drawCropEdgeGrips(around: cropViewRect, into: context)

        drawCropDimensionPill(for: draftCrop, cropViewRect: cropViewRect, into: context)
    }

    private func drawCropEdgeGrips(around rect: CGRect, into context: CGContext) {
        let gripLength: CGFloat = min(22, max(10, min(rect.width, rect.height) * 0.25))
        let gripThickness: CGFloat = 4.0

        let grips: [CGRect] = [
            CGRect(x: rect.midX - gripLength * 0.5, y: rect.minY - gripThickness * 0.5, width: gripLength, height: gripThickness),
            CGRect(x: rect.midX - gripLength * 0.5, y: rect.maxY - gripThickness * 0.5, width: gripLength, height: gripThickness),
            CGRect(x: rect.minX - gripThickness * 0.5, y: rect.midY - gripLength * 0.5, width: gripThickness, height: gripLength),
            CGRect(x: rect.maxX - gripThickness * 0.5, y: rect.midY - gripLength * 0.5, width: gripThickness, height: gripLength)
        ]

        context.saveGState()
        context.setShadow(offset: .zero, blur: 4, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.48))
        for grip in grips {
            let path = CGPath(roundedRect: grip, cornerWidth: gripThickness * 0.5, cornerHeight: gripThickness * 0.5, transform: nil)
            context.addPath(path)
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.98))
            context.fillPath()
        }
        context.restoreGState()
    }

    private func drawCropCornerMarks(around rect: CGRect, into context: CGContext) {
        let arm = min(16, min(rect.width, rect.height) * 0.25)
        guard arm >= 4 else { return }

        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + arm))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))
        path.move(to: CGPoint(x: rect.maxX - arm, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + arm))
        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - arm))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))
        path.move(to: CGPoint(x: rect.minX + arm, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - arm))

        context.saveGState()
        context.setShadow(offset: .zero, blur: 4, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55))
        context.addPath(path)
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.setLineWidth(3.0)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
        context.restoreGState()
    }

    private func drawCropDimensionPill(for draftCrop: ImageRect, cropViewRect: CGRect, into context: CGContext) {
        let w = max(1, Int(draftCrop.width.rounded()))
        let h = max(1, Int(draftCrop.height.rounded()))
        let label = "\(w) × \(h) px" as NSString

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = label.size(withAttributes: attrs)
        let padX: CGFloat = 10
        let padY: CGFloat = 5
        let pillW = textSize.width + padX * 2
        let pillH = textSize.height + padY * 2

        let preferredX = cropViewRect.midX - pillW * 0.5
        let preferredY = cropViewRect.minY - pillH - 12
        let x = min(max(preferredX, 12), bounds.maxX - pillW - 12)
        let y = preferredY >= 12 ? preferredY : min(cropViewRect.minY + 12, bounds.maxY - pillH - 64)
        let pillRect = CGRect(x: x, y: y, width: pillW, height: pillH)

        let path = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -2), blur: 8, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
        context.addPath(path)
        context.setFillColor(CGColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 0.88))
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
        context.setLineWidth(1.0)
        context.strokePath()
        context.restoreGState()

        label.draw(
            at: CGPoint(x: pillRect.minX + padX, y: pillRect.minY + (pillH - textSize.height) * 0.5),
            withAttributes: attrs
        )
    }

    private func contrastingNSColor(for color: RGBAColor) -> NSColor {
        let luminance = 0.2126 * color.red + 0.7152 * color.green + 0.0722 * color.blue
        return luminance > 0.68 ? NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1.0) : .white
    }
}

public struct CanvasViewRepresentable: NSViewRepresentable {
    @ObservedObject public var store: EditorStore
    public let onViewportSizeChange: @MainActor (CGSize) -> Void

    public init(
        store: EditorStore,
        onViewportSizeChange: @escaping @MainActor (CGSize) -> Void
    ) {
        self.store = store
        self.onViewportSizeChange = onViewportSizeChange
    }

    public func makeNSView(context: Context) -> CanvasNSView {
        CanvasNSView(store: store, onViewportSizeChange: onViewportSizeChange)
    }

    public func updateNSView(_ nsView: CanvasNSView, context: Context) {
        nsView.needsDisplay = true
    }
}
