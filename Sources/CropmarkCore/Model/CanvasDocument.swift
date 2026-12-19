import CoreGraphics
import Foundation

public struct CanvasDocument: Sendable, Equatable, Hashable, Codable {
    public var sourceSize: ImageSize
    public var backingScale: CGFloat
    public var cropRect: ImageRect?
    public var annotations: [Annotation]
    public var backdrop: BackdropStyle
    public var nextStepNumber: Int

    public init(
        sourceSize: ImageSize,
        backingScale: CGFloat = 2.0,
        cropRect: ImageRect? = nil,
        annotations: [Annotation] = [],
        backdrop: BackdropStyle = .none,
        nextStepNumber: Int = 1
    ) {
        self.sourceSize = sourceSize.clampedNonNegative
        self.backingScale = max(1.0, backingScale)
        self.cropRect = cropRect
        self.annotations = annotations
        self.backdrop = backdrop
        self.nextStepNumber = max(1, nextStepNumber)
    }

    public var sourceBounds: ImageRect {
        ImageRect(origin: .zero, size: sourceSize)
    }

    public var effectiveCropRect: ImageRect {
        guard let cropRect else {
            return sourceBounds
        }
        let clamped = cropRect.normalized.clamped(to: sourceBounds)
        return clamped.isEmpty ? sourceBounds : clamped
    }

    public var croppedSize: ImageSize {
        effectiveCropRect.size
    }

    public var outputLayout: BackdropLayout {
        BackdropLayout.compute(croppedSize: croppedSize, backdrop: backdrop)
    }

    public var outputSize: ImageSize {
        outputLayout.outputSize
    }
}
