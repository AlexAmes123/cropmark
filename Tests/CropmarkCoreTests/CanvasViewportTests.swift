import CoreGraphics
import CropmarkCore
import Testing

@Suite("CanvasViewport")
struct CanvasViewportTests {
    @Test("Fit scale fits canvas inside viewport minus margin and centers it")
    func fitScaleAndCentering() {
        let canvas = ImageSize(width: 1000, height: 500)
        let viewportSize = CGSize(width: 564, height: 464)
        let scale = CanvasViewport.fitScale(canvasSize: canvas, viewportSize: viewportSize, margin: 32)
        // Available is 500x400 -> limiting axis is width: 500 / 1000 = 0.5
        #expect(abs(scale - 0.5) < 0.0001)

        let fitted = CanvasViewport.fitted(canvasSize: canvas, viewportSize: viewportSize, margin: 32)
        #expect(abs(fitted.zoom - 0.5) < 0.0001)
        let viewRect = fitted.canvasRectToView(ImageRect(origin: .zero, size: canvas))
        #expect(abs(viewRect.width - 500) < 0.001)
        #expect(abs(viewRect.height - 250) < 0.001)
        #expect(abs(viewRect.midX - viewportSize.width * 0.5) < 0.001)
        #expect(abs(viewRect.midY - viewportSize.height * 0.5) < 0.001)
    }

    @Test("viewToCanvas and canvasToView round-trip accurately")
    func coordinateRoundTrip() {
        let viewport = CanvasViewport(zoom: 1.75, panOffset: CGPoint(x: 48, y: -22))
        let original = ImagePoint(x: 312.5, y: 184.25)
        let viewPt = viewport.canvasToView(original)
        let roundTripped = viewport.viewToCanvas(viewPt)

        #expect(abs(roundTripped.x - original.x) < 0.0001)
        #expect(abs(roundTripped.y - original.y) < 0.0001)
    }

    @Test("Zooming around a cursor point keeps the underlying canvas point stationary")
    func zoomAroundCursorKeepsAnchorStationary() {
        let initial = CanvasViewport(zoom: 1.0, panOffset: CGPoint(x: 40, y: 60))
        let cursor = CGPoint(x: 310, y: 225)
        let canvasBefore = initial.viewToCanvas(cursor)

        let zoomedIn = initial.zoomedAround(viewPoint: cursor, factor: 2.5)
        let viewAfter = zoomedIn.canvasToView(canvasBefore)
        let canvasAfter = zoomedIn.viewToCanvas(cursor)

        #expect(abs(zoomedIn.zoom - 2.5) < 0.0001)
        #expect(abs(viewAfter.x - cursor.x) < 0.001)
        #expect(abs(viewAfter.y - cursor.y) < 0.001)
        #expect(abs(canvasAfter.x - canvasBefore.x) < 0.001)
        #expect(abs(canvasAfter.y - canvasBefore.y) < 0.001)
    }
}
