import CoreGraphics
import Foundation

public struct CanvasViewport: Sendable, Equatable {
    public static let minZoom: CGFloat = 0.1
    public static let maxZoom: CGFloat = 16.0

    public var zoom: CGFloat
    public var panOffset: CGPoint

    public init(zoom: CGFloat = 1.0, panOffset: CGPoint = .zero) {
        self.zoom = min(max(zoom, Self.minZoom), Self.maxZoom)
        self.panOffset = panOffset
    }

    public static func fitScale(
        canvasSize: ImageSize,
        viewportSize: CGSize,
        margin: CGFloat = 32
    ) -> CGFloat {
        guard canvasSize.width > 0, canvasSize.height > 0 else {
            return 1.0
        }
        let availableWidth = max(1, viewportSize.width - margin * 2)
        let availableHeight = max(1, viewportSize.height - margin * 2)
        let scale = min(availableWidth / canvasSize.width, availableHeight / canvasSize.height)
        return min(max(scale, Self.minZoom), Self.maxZoom)
    }

    public static func fitted(
        canvasSize: ImageSize,
        viewportSize: CGSize,
        margin: CGFloat = 32
    ) -> CanvasViewport {
        let scale = fitScale(canvasSize: canvasSize, viewportSize: viewportSize, margin: margin)
        let offset = CGPoint(
            x: (viewportSize.width - canvasSize.width * scale) * 0.5,
            y: (viewportSize.height - canvasSize.height * scale) * 0.5
        )
        return CanvasViewport(zoom: scale, panOffset: offset)
    }

    public func viewToCanvas(_ viewPoint: CGPoint) -> ImagePoint {
        ImagePoint(
            x: (viewPoint.x - panOffset.x) / zoom,
            y: (viewPoint.y - panOffset.y) / zoom
        )
    }

    public func canvasToView(_ canvasPoint: ImagePoint) -> CGPoint {
        CGPoint(
            x: canvasPoint.x * zoom + panOffset.x,
            y: canvasPoint.y * zoom + panOffset.y
        )
    }

    public func canvasRectToView(_ canvasRect: ImageRect) -> CGRect {
        let norm = canvasRect.normalized
        let topLeft = canvasToView(norm.origin)
        return CGRect(
            x: topLeft.x,
            y: topLeft.y,
            width: norm.width * zoom,
            height: norm.height * zoom
        )
    }

    public func viewToImage(_ viewPoint: CGPoint, layout: BackdropLayout) -> ImagePoint {
        let canvasPoint = viewToCanvas(viewPoint)
        return canvasPoint - layout.screenshotFrame.origin
    }

    public func imageToView(_ imagePoint: ImagePoint, layout: BackdropLayout) -> CGPoint {
        canvasToView(imagePoint + layout.screenshotFrame.origin)
    }

    public func panned(by delta: CGPoint) -> CanvasViewport {
        CanvasViewport(
            zoom: zoom,
            panOffset: CGPoint(x: panOffset.x + delta.x, y: panOffset.y + delta.y)
        )
    }

    public func zoomedAround(
        viewPoint: CGPoint,
        factor: CGFloat,
        minZoom: CGFloat = CanvasViewport.minZoom,
        maxZoom: CGFloat = CanvasViewport.maxZoom
    ) -> CanvasViewport {
        guard factor > 0 else { return self }
        let anchorCanvas = viewToCanvas(viewPoint)
        let clampedZoom = min(max(zoom * factor, minZoom), maxZoom)
        let newOffset = CGPoint(
            x: viewPoint.x - anchorCanvas.x * clampedZoom,
            y: viewPoint.y - anchorCanvas.y * clampedZoom
        )
        return CanvasViewport(zoom: clampedZoom, panOffset: newOffset)
    }
}
