import CoreGraphics
import Foundation

public enum CropDragMode: Sendable, Equatable {
    case creating(anchor: ImagePoint)
    case moving(original: ImageRect, dragStart: ImagePoint)
    case resizing(original: ImageRect, handle: ResizeHandle)
}

public enum InteractionState: Sendable, Equatable {
    case idle
    case creatingAnnotation(draft: Annotation, anchor: ImagePoint)
    case movingAnnotation(id: UUID, original: Annotation, dragStart: ImagePoint)
    case resizingAnnotation(id: UUID, original: Annotation, handle: ResizeHandle)
    case editingArrowEndpoint(id: UUID, original: Annotation, endpoint: ArrowEndpoint)
    case adjustingCrop(draftCrop: ImageRect, mode: CropDragMode)
    case editingText(id: UUID)
    case panning(startOffset: CGPoint, dragStart: CGPoint)
}
