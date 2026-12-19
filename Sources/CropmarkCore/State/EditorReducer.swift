import CoreGraphics
import Foundation

public enum HitResult: Sendable, Equatable {
    case handle(UUID, ResizeHandle)
    case arrowEndpoint(UUID, ArrowEndpoint)
    case annotation(UUID)
    case none
}

public enum HitTester {
    public static func hitTest(
        document: CanvasDocument,
        selectedID: UUID? = nil,
        at point: ImagePoint,
        tolerance: CGFloat = 10
    ) -> HitResult {
        let handleTol = max(10, tolerance)

        if let selectedID,
           let selected = document.annotations.first(where: { $0.id == selectedID }) {
            if case .arrow = selected.kind {
                for endpoint in [ArrowEndpoint.end, .start, .control] {
                    if let endpointPoint = selected.arrowEndpointPoint(for: endpoint),
                       endpointPoint.distance(to: point) <= handleTol {
                        return .arrowEndpoint(selected.id, endpoint)
                    }
                }
            } else if !selected.resizeHandles.isEmpty {
                let rect = selected.boundingRect
                for handle in selected.resizeHandles {
                    if rect.handlePoint(for: handle).distance(to: point) <= handleTol {
                        return .handle(selected.id, handle)
                    }
                }
            }
        }

        for annotation in document.annotations.reversed() {
            if annotation.hitTest(point: point, tolerance: tolerance) {
                return .annotation(annotation.id)
            }
        }

        return .none
    }
}

public struct EditorState: Sendable, Equatable {
    public var history: HistoryStack<CanvasDocument>
    public var activeTool: EditorTool
    public var selectedAnnotationID: UUID?
    public var activeStyle: AnnotationStyle
    public var activeRedactMode: RedactMode
    public var interaction: InteractionState
    public var draftCropRect: ImageRect?
    public var backdropDragBaseline: CanvasDocument?

    public init(
        document: CanvasDocument,
        activeTool: EditorTool = .select,
        activeStyle: AnnotationStyle = .default,
        activeRedactMode: RedactMode = .defaultPixelate,
        maxHistoryDepth: Int = 100
    ) {
        self.history = HistoryStack(initial: document, maxDepth: maxHistoryDepth)
        self.activeTool = activeTool
        self.selectedAnnotationID = nil
        self.activeStyle = activeStyle
        self.activeRedactMode = activeRedactMode
        self.interaction = .idle
        self.draftCropRect = activeTool == .crop ? document.effectiveCropRect : nil
        self.backdropDragBaseline = nil
    }

    public var document: CanvasDocument {
        history.current
    }

    public var selectedAnnotation: Annotation? {
        guard let selectedAnnotationID else { return nil }
        return document.annotations.first { $0.id == selectedAnnotationID }
    }

    public var displayDocument: CanvasDocument {
        if case let .creatingAnnotation(draft, _) = interaction {
            var doc = document
            doc.annotations.append(draft)
            return doc
        }
        return document
    }
}

public enum EditorAction: Sendable, Equatable {
    case selectTool(EditorTool)
    case pointerDown(point: ImagePoint, shiftPressed: Bool = false, tolerance: CGFloat = 10)
    case pointerDragged(point: ImagePoint, shiftPressed: Bool = false)
    case pointerUp(point: ImagePoint, shiftPressed: Bool = false)
    case selectAnnotation(UUID?)
    case deleteSelected
    case duplicateSelected
    case nudgeSelected(dx: CGFloat, dy: CGFloat)
    case bringForward
    case sendBackward
    case updateStyle(AnnotationStyle)
    case updateStrokeColor(RGBAColor)
    case updateFillColor(RGBAColor?)
    case updateStrokeWidth(CGFloat)
    case updateFontSize(CGFloat)
    case updateRedactMode(RedactMode)
    case updateText(id: UUID, text: String)
    case finishTextEditing
    case setDraftCrop(ImageRect)
    case applyCrop
    case cancelCrop
    case resetCrop
    case updateBackdrop(BackdropStyle, commit: Bool = true)
    case undo
    case redo
    case cancelInteraction
}

public enum EditorReducer {
    public static func reduce(state: EditorState, action: EditorAction) -> EditorState {
        var next = state

        switch action {
        case let .selectTool(tool):
            let previousTool = next.activeTool
            next.interaction = .idle
            next.activeTool = tool
            next.activeStyle = tool.adjustedStyle(from: next.activeStyle, previousTool: previousTool)
            if tool == .crop {
                next.selectedAnnotationID = nil
                next.draftCropRect = next.document.effectiveCropRect
            } else if previousTool == .crop {
                next.draftCropRect = nil
            }

        case let .pointerDown(point, shiftPressed, tolerance):
            handlePointerDown(state: &next, point: point, shiftPressed: shiftPressed, tolerance: tolerance)

        case let .pointerDragged(point, shiftPressed):
            handlePointerDragged(state: &next, point: point, shiftPressed: shiftPressed)

        case let .pointerUp(point, shiftPressed):
            handlePointerUp(state: &next, point: point, shiftPressed: shiftPressed)

        case let .selectAnnotation(id):
            next.interaction = .idle
            if let id, let ann = next.document.annotations.first(where: { $0.id == id }) {
                next.selectedAnnotationID = id
                next.activeStyle = ann.style
                if case let .redact(_, mode) = ann.kind {
                    next.activeRedactMode = mode
                }
            } else {
                next.selectedAnnotationID = nil
            }

        case .deleteSelected:
            guard let id = next.selectedAnnotationID else { break }
            var doc = next.document
            let originalCount = doc.annotations.count
            doc.annotations.removeAll { $0.id == id }
            if doc.annotations.count != originalCount {
                next.history.push(doc)
            }
            next.selectedAnnotationID = nil
            if case .editingText(id) = next.interaction {
                next.interaction = .idle
            }

        case .duplicateSelected:
            guard let selected = next.selectedAnnotation else { break }
            var doc = next.document
            var copy = selected.translated(by: ImagePoint(x: 20, y: 20))
            copy.id = UUID()
            if case let .stepBadge(center, _) = copy.kind {
                copy.kind = .stepBadge(center: center, number: doc.nextStepNumber)
                doc.nextStepNumber += 1
            }
            doc.annotations.append(copy)
            next.history.push(doc)
            next.selectedAnnotationID = copy.id

        case let .nudgeSelected(dx, dy):
            guard let id = next.selectedAnnotationID,
                  let idx = next.document.annotations.firstIndex(where: { $0.id == id }) else {
                break
            }
            var doc = next.document
            doc.annotations[idx] = doc.annotations[idx].translated(by: ImagePoint(x: dx, y: dy))
            next.history.push(doc)

        case .bringForward:
            guard let id = next.selectedAnnotationID,
                  let idx = next.document.annotations.firstIndex(where: { $0.id == id }),
                  idx + 1 < next.document.annotations.count else {
                break
            }
            var doc = next.document
            doc.annotations.swapAt(idx, idx + 1)
            next.history.push(doc)

        case .sendBackward:
            guard let id = next.selectedAnnotationID,
                  let idx = next.document.annotations.firstIndex(where: { $0.id == id }),
                  idx > 0 else {
                break
            }
            var doc = next.document
            doc.annotations.swapAt(idx, idx - 1)
            next.history.push(doc)

        case let .updateStyle(style):
            next.activeStyle = style
            applyToSelected(state: &next) { $0.style = style }

        case let .updateStrokeColor(color):
            next.activeStyle.strokeColor = color
            applyToSelected(state: &next) { $0.style.strokeColor = color }

        case let .updateFillColor(color):
            next.activeStyle.fillColor = color
            applyToSelected(state: &next) { $0.style.fillColor = color }

        case let .updateStrokeWidth(width):
            let clamped = max(1, width)
            next.activeStyle.strokeWidth = clamped
            applyToSelected(state: &next) { $0.style.strokeWidth = clamped }

        case let .updateFontSize(size):
            let clamped = max(8, size)
            next.activeStyle.fontSize = clamped
            applyToSelected(state: &next) { $0.style.fontSize = clamped }

        case let .updateRedactMode(mode):
            next.activeRedactMode = mode
            applyToSelected(state: &next) { annotation in
                if case let .redact(rect, _) = annotation.kind {
                    annotation.kind = .redact(rect: rect, mode: mode)
                }
            }

        case let .updateText(id, text):
            guard let idx = next.document.annotations.firstIndex(where: { $0.id == id }),
                  case let .text(origin, _, maxWidth, backgroundPill) = next.document.annotations[idx].kind else {
                break
            }
            var doc = next.document
            doc.annotations[idx].kind = .text(
                origin: origin,
                text: text,
                maxWidth: maxWidth,
                backgroundPill: backgroundPill
            )
            next.history.push(doc)

        case .finishTextEditing:
            if case let .editingText(id) = next.interaction {
                next.interaction = .idle
                if let idx = next.document.annotations.firstIndex(where: { $0.id == id }),
                   case let .text(_, text, _, _) = next.document.annotations[idx].kind,
                   text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    var doc = next.document
                    doc.annotations.remove(at: idx)
                    next.history.push(doc)
                    if next.selectedAnnotationID == id {
                        next.selectedAnnotationID = nil
                    }
                }
            }

        case let .setDraftCrop(rect):
            let clamped = rect.normalized.clamped(to: next.document.sourceBounds)
            if !clamped.isEmpty {
                next.draftCropRect = clamped
            }

        case .applyCrop:
            guard let rawCrop = next.draftCropRect else {
                next.activeTool = .select
                next.interaction = .idle
                break
            }
            let bounds = next.document.sourceBounds
            let newCrop = rawCrop.normalized.clamped(to: bounds)
            guard newCrop.width >= 1, newCrop.height >= 1 else {
                next.draftCropRect = nil
                next.activeTool = .select
                next.interaction = .idle
                break
            }

            let oldCrop = next.document.effectiveCropRect
            let delta = ImagePoint(x: oldCrop.x - newCrop.x, y: oldCrop.y - newCrop.y)
            var doc = next.document
            doc.annotations = doc.annotations.map { $0.translated(by: delta) }
            doc.cropRect = (newCrop == bounds) ? nil : newCrop
            next.history.push(doc)
            next.draftCropRect = nil
            next.interaction = .idle
            next.activeTool = .select

        case .cancelCrop:
            next.draftCropRect = nil
            next.interaction = .idle
            next.activeTool = .select

        case .resetCrop:
            let oldCrop = next.document.effectiveCropRect
            if next.document.cropRect != nil {
                var doc = next.document
                let delta = ImagePoint(x: oldCrop.x, y: oldCrop.y)
                doc.annotations = doc.annotations.map { $0.translated(by: delta) }
                doc.cropRect = nil
                next.history.push(doc)
            }
            next.draftCropRect = next.activeTool == .crop ? next.document.sourceBounds : nil
            next.interaction = .idle

        case let .updateBackdrop(backdrop, commit):
            var updatedDoc = next.document
            updatedDoc.backdrop = backdrop
            if commit {
                if let baseline = next.backdropDragBaseline {
                    next.history.replaceCurrent(baseline)
                    next.backdropDragBaseline = nil
                }
                next.history.push(updatedDoc)
            } else {
                if next.backdropDragBaseline == nil {
                    next.backdropDragBaseline = next.document
                }
                next.history.replaceCurrent(updatedDoc)
            }

        case .undo:
            next.backdropDragBaseline = nil
            next.interaction = .idle
            next.history.undo()
            if let selectedID = next.selectedAnnotationID,
               !next.document.annotations.contains(where: { $0.id == selectedID }) {
                next.selectedAnnotationID = nil
            }
            if next.activeTool == .crop {
                next.draftCropRect = next.document.effectiveCropRect
            }

        case .redo:
            next.backdropDragBaseline = nil
            next.interaction = .idle
            next.history.redo()
            if let selectedID = next.selectedAnnotationID,
               !next.document.annotations.contains(where: { $0.id == selectedID }) {
                next.selectedAnnotationID = nil
            }
            if next.activeTool == .crop {
                next.draftCropRect = next.document.effectiveCropRect
            }

        case .cancelInteraction:
            revertTransientDragIfNeeded(state: &next)
            next.interaction = .idle
        }

        return next
    }

    private static func applyToSelected(
        state: inout EditorState,
        mutate: (inout Annotation) -> Void
    ) {
        guard let id = state.selectedAnnotationID,
              let idx = state.document.annotations.firstIndex(where: { $0.id == id }) else {
            return
        }
        var doc = state.document
        mutate(&doc.annotations[idx])
        state.history.push(doc)
    }

    private static func revertTransientDragIfNeeded(state: inout EditorState) {
        switch state.interaction {
        case let .movingAnnotation(id, original, _),
             let .resizingAnnotation(id, original, _),
             let .editingArrowEndpoint(id, original, _):
            if let idx = state.document.annotations.firstIndex(where: { $0.id == id }) {
                var doc = state.document
                doc.annotations[idx] = original
                state.history.replaceCurrent(doc)
            }
        default:
            break
        }
    }

    private static func handlePointerDown(
        state: inout EditorState,
        point: ImagePoint,
        shiftPressed: Bool,
        tolerance: CGFloat
    ) {
        switch state.activeTool {
        case .select:
            let hit = HitTester.hitTest(
                document: state.document,
                selectedID: state.selectedAnnotationID,
                at: point,
                tolerance: tolerance
            )
            switch hit {
            case let .handle(id, handle):
                guard let ann = state.document.annotations.first(where: { $0.id == id }) else { return }
                state.selectedAnnotationID = id
                state.interaction = .resizingAnnotation(id: id, original: ann, handle: handle)

            case let .arrowEndpoint(id, endpoint):
                guard let ann = state.document.annotations.first(where: { $0.id == id }) else { return }
                state.selectedAnnotationID = id
                state.interaction = .editingArrowEndpoint(id: id, original: ann, endpoint: endpoint)

            case let .annotation(id):
                guard let ann = state.document.annotations.first(where: { $0.id == id }) else { return }
                state.selectedAnnotationID = id
                state.activeStyle = ann.style
                if case let .redact(_, mode) = ann.kind {
                    state.activeRedactMode = mode
                }
                state.interaction = .movingAnnotation(id: id, original: ann, dragStart: point)

            case .none:
                state.selectedAnnotationID = nil
                state.interaction = .idle
            }

        case .crop:
            let bounds = state.document.sourceBounds
            let currentCrop = (state.draftCropRect ?? state.document.effectiveCropRect).normalized.clamped(to: bounds)
            let handleTol = max(12, tolerance)
            for handle in ResizeHandle.allCases {
                if currentCrop.handlePoint(for: handle).distance(to: point) <= handleTol {
                    state.draftCropRect = currentCrop
                    state.interaction = .adjustingCrop(
                        draftCrop: currentCrop,
                        mode: .resizing(original: currentCrop, handle: handle)
                    )
                    return
                }
            }
            if currentCrop.contains(point) {
                state.draftCropRect = currentCrop
                state.interaction = .adjustingCrop(
                    draftCrop: currentCrop,
                    mode: .moving(original: currentCrop, dragStart: point)
                )
            } else {
                let clamped = point.clamped(to: bounds)
                let startRect = ImageRect(origin: clamped, size: .zero)
                state.draftCropRect = startRect
                state.interaction = .adjustingCrop(
                    draftCrop: startRect,
                    mode: .creating(anchor: clamped)
                )
            }

        case .stepBadge:
            var doc = state.document
            let badge = Annotation(
                kind: .stepBadge(center: point, number: doc.nextStepNumber),
                style: state.activeStyle
            )
            doc.annotations.append(badge)
            doc.nextStepNumber += 1
            state.history.push(doc)
            state.selectedAnnotationID = badge.id
            state.interaction = .idle

        case .text:
            var doc = state.document
            let defaultWidth = max(220, doc.croppedSize.width * 0.4)
            let textAnn = Annotation(
                kind: .text(origin: point, text: "", maxWidth: defaultWidth, backgroundPill: true),
                style: state.activeStyle
            )
            doc.annotations.append(textAnn)
            state.history.push(doc)
            state.selectedAnnotationID = textAnn.id
            state.interaction = .editingText(id: textAnn.id)

        case .arrow:
            let draft = Annotation(
                kind: .arrow(start: point, end: point, curvature: 0),
                style: state.activeStyle
            )
            state.interaction = .creatingAnnotation(draft: draft, anchor: point)

        case .rectangle:
            let draft = Annotation(
                kind: .rectangle(rect: ImageRect(origin: point, size: .zero)),
                style: state.activeStyle
            )
            state.interaction = .creatingAnnotation(draft: draft, anchor: point)

        case .ellipse:
            let draft = Annotation(
                kind: .ellipse(rect: ImageRect(origin: point, size: .zero)),
                style: state.activeStyle
            )
            state.interaction = .creatingAnnotation(draft: draft, anchor: point)

        case .redact:
            let draft = Annotation(
                kind: .redact(rect: ImageRect(origin: point, size: .zero), mode: state.activeRedactMode),
                style: state.activeStyle
            )
            state.interaction = .creatingAnnotation(draft: draft, anchor: point)

        case .highlight:
            let draft = Annotation(
                kind: .highlight(points: [point]),
                style: state.activeStyle
            )
            state.interaction = .creatingAnnotation(draft: draft, anchor: point)

        case .pen:
            let draft = Annotation(
                kind: .pen(points: [point]),
                style: state.activeStyle
            )
            state.interaction = .creatingAnnotation(draft: draft, anchor: point)
        }
    }

    private static func handlePointerDragged(
        state: inout EditorState,
        point: ImagePoint,
        shiftPressed: Bool
    ) {
        switch state.interaction {
        case .creatingAnnotation(var draft, let anchor):
            updateDraft(&draft, anchor: anchor, point: point, shiftPressed: shiftPressed)
            state.interaction = .creatingAnnotation(draft: draft, anchor: anchor)

        case let .movingAnnotation(id, original, dragStart):
            guard let idx = state.document.annotations.firstIndex(where: { $0.id == id }) else { return }
            let delta = point - dragStart
            var doc = state.document
            doc.annotations[idx] = original.translated(by: delta)
            state.history.replaceCurrent(doc)

        case let .resizingAnnotation(id, original, handle):
            guard let idx = state.document.annotations.firstIndex(where: { $0.id == id }) else { return }
            var doc = state.document
            doc.annotations[idx] = original.resized(handle: handle, to: point, lockAspect: shiftPressed)
            state.history.replaceCurrent(doc)

        case let .editingArrowEndpoint(id, original, endpoint):
            guard let idx = state.document.annotations.firstIndex(where: { $0.id == id }) else { return }
            var doc = state.document
            doc.annotations[idx] = original.editingArrowEndpoint(endpoint, to: point, snapAngle: shiftPressed)
            state.history.replaceCurrent(doc)

        case let .adjustingCrop(_, mode):
            let bounds = state.document.sourceBounds
            let clampedPoint = point.clamped(to: bounds)
            let updatedCrop: ImageRect
            switch mode {
            case let .creating(anchor):
                let raw = shiftPressed
                    ? ImageRect.square(from: anchor, to: clampedPoint)
                    : ImageRect(from: anchor, to: clampedPoint)
                updatedCrop = raw.clamped(to: bounds)
            case let .moving(original, dragStart):
                updatedCrop = original.translatedClamped(by: point - dragStart, inside: bounds)
            case let .resizing(original, handle):
                updatedCrop = original
                    .resized(handle: handle, to: clampedPoint, minimumSize: 8, lockAspect: shiftPressed)
                    .clamped(to: bounds)
            }
            state.draftCropRect = updatedCrop
            state.interaction = .adjustingCrop(draftCrop: updatedCrop, mode: mode)

        case .idle, .editingText, .panning:
            break
        }
    }

    private static func handlePointerUp(
        state: inout EditorState,
        point: ImagePoint,
        shiftPressed: Bool
    ) {
        switch state.interaction {
        case .creatingAnnotation(var draft, let anchor):
            updateDraft(&draft, anchor: anchor, point: point, shiftPressed: shiftPressed)
            state.interaction = .idle
            if isValidCreatedAnnotation(draft) {
                var doc = state.document
                doc.annotations.append(draft)
                state.history.push(doc)
                state.selectedAnnotationID = draft.id
            }

        case let .movingAnnotation(id, original, _),
             let .resizingAnnotation(id, original, _),
             let .editingArrowEndpoint(id, original, _):
            handlePointerDragged(state: &state, point: point, shiftPressed: shiftPressed)
            state.interaction = .idle
            guard let idx = state.document.annotations.firstIndex(where: { $0.id == id }) else { return }
            let finalDoc = state.document
            guard finalDoc.annotations[idx] != original else { return }
            var preDragDoc = finalDoc
            preDragDoc.annotations[idx] = original
            state.history.replaceCurrent(preDragDoc)
            state.history.push(finalDoc)

        case .adjustingCrop:
            handlePointerDragged(state: &state, point: point, shiftPressed: shiftPressed)
            if case let .adjustingCrop(finalCrop, _) = state.interaction {
                if finalCrop.width >= 4, finalCrop.height >= 4 {
                    state.draftCropRect = finalCrop
                } else {
                    state.draftCropRect = state.document.effectiveCropRect
                }
            }
            state.interaction = .idle

        case .idle, .editingText, .panning:
            break
        }
    }

    private static func updateDraft(
        _ draft: inout Annotation,
        anchor: ImagePoint,
        point: ImagePoint,
        shiftPressed: Bool
    ) {
        switch draft.kind {
        case let .arrow(start, _, curvature):
            let end = shiftPressed ? Annotation.snappedPoint(from: start, to: point) : point
            draft.kind = .arrow(start: start, end: end, curvature: curvature)
        case .rectangle:
            let rect = shiftPressed ? ImageRect.square(from: anchor, to: point) : ImageRect(from: anchor, to: point)
            draft.kind = .rectangle(rect: rect)
        case .ellipse:
            let rect = shiftPressed ? ImageRect.square(from: anchor, to: point) : ImageRect(from: anchor, to: point)
            draft.kind = .ellipse(rect: rect)
        case let .redact(_, mode):
            let rect = shiftPressed ? ImageRect.square(from: anchor, to: point) : ImageRect(from: anchor, to: point)
            draft.kind = .redact(rect: rect, mode: mode)
        case var .highlight(points):
            if shiftPressed {
                let end = Annotation.snappedPoint(from: anchor, to: point)
                points = [anchor, end]
            } else if let last = points.last, last.distance(to: point) >= 1.5 {
                points.append(point)
            }
            draft.kind = .highlight(points: points)
        case var .pen(points):
            if shiftPressed {
                let end = Annotation.snappedPoint(from: anchor, to: point)
                points = [anchor, end]
            } else if let last = points.last, last.distance(to: point) >= 1.5 {
                points.append(point)
            }
            draft.kind = .pen(points: points)
        case .text, .stepBadge:
            break
        }
    }

    private static func isValidCreatedAnnotation(_ annotation: Annotation) -> Bool {
        switch annotation.kind {
        case let .arrow(start, end, _):
            start.distance(to: end) >= 4
        case let .rectangle(rect), let .ellipse(rect):
            rect.width >= 3 || rect.height >= 3
        case let .redact(rect, _):
            rect.width >= 4 && rect.height >= 4
        case let .highlight(points), let .pen(points):
            !points.isEmpty
        case .text, .stepBadge:
            true
        }
    }
}
