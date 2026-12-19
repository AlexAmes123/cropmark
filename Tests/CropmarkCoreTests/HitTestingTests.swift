import CoreGraphics
import CropmarkCore
import Testing

@Suite("HitTesting")
struct HitTestingTests {
    @Test("Hollow rectangle hits edges but ignores interior, while filled rectangle hits interior")
    func rectangleEdgeVsInterior() {
        let hollow = Annotation(
            kind: .rectangle(rect: ImageRect(x: 100, y: 100, width: 200, height: 150)),
            style: AnnotationStyle(strokeColor: .coralRed, fillColor: nil, strokeWidth: 4)
        )
        #expect(hollow.hitTest(point: ImagePoint(x: 100, y: 175), tolerance: 8))
        #expect(hollow.hitTest(point: ImagePoint(x: 200, y: 100), tolerance: 8))
        #expect(!hollow.hitTest(point: ImagePoint(x: 200, y: 175), tolerance: 8))

        let filled = Annotation(
            kind: .rectangle(rect: ImageRect(x: 100, y: 100, width: 200, height: 150)),
            style: AnnotationStyle(strokeColor: .coralRed, fillColor: .skyBlue, strokeWidth: 4)
        )
        #expect(filled.hitTest(point: ImagePoint(x: 200, y: 175), tolerance: 8))
    }

    @Test("Curved arrow hit testing follows the Bezier curve")
    func curvedArrowHitTest() {
        let arrow = Annotation(
            kind: .arrow(
                start: ImagePoint(x: 50, y: 200),
                end: ImagePoint(x: 250, y: 200),
                curvature: -80
            ),
            style: AnnotationStyle(strokeWidth: 5)
        )
        let apex = arrow.arrowEndpointPoint(for: .control)!
        #expect(arrow.hitTest(point: apex, tolerance: 10))
        // Straight chord midpoint (150, 200) is 40px away from the curve apex -> should miss
        #expect(!arrow.hitTest(point: ImagePoint(x: 150, y: 200), tolerance: 10))
    }

    @Test("Step badge hit testing checks circular radius")
    func stepBadgeHitTest() {
        let badge = Annotation(
            kind: .stepBadge(center: ImagePoint(x: 120, y: 120), number: 1),
            style: AnnotationStyle(fontSize: 24)
        )
        #expect(badge.hitTest(point: ImagePoint(x: 120, y: 120), tolerance: 6))
        #expect(badge.hitTest(point: ImagePoint(x: 120 + badge.stepBadgeRadius, y: 120), tolerance: 6))
        #expect(!badge.hitTest(point: ImagePoint(x: 120 + badge.stepBadgeRadius + 25, y: 120), tolerance: 6))
    }

    @Test("Selected resize handles and arrow endpoints take priority over annotation bodies")
    func handlesTakePriorityOverBodies() {
        let rectAnn = Annotation(
            kind: .rectangle(rect: ImageRect(x: 50, y: 50, width: 100, height: 80)),
            style: AnnotationStyle(fillColor: .skyBlue)
        )
        let arrowAnn = Annotation(
            kind: .arrow(start: ImagePoint(x: 200, y: 100), end: ImagePoint(x: 320, y: 100), curvature: 0)
        )
        let doc = CanvasDocument(
            sourceSize: ImageSize(width: 500, height: 400),
            annotations: [rectAnn, arrowAnn]
        )

        let handleHit = HitTester.hitTest(
            document: doc,
            selectedID: rectAnn.id,
            at: ImagePoint(x: 150, y: 130),
            tolerance: 10
        )
        #expect(handleHit == .handle(rectAnn.id, .bottomRight))

        let arrowTipHit = HitTester.hitTest(
            document: doc,
            selectedID: arrowAnn.id,
            at: ImagePoint(x: 320, y: 100),
            tolerance: 10
        )
        #expect(arrowTipHit == .arrowEndpoint(arrowAnn.id, .end))
    }

    @Test("Topmost annotation in z-order wins overlapping hit tests")
    func topmostZOrderWins() {
        let bottom = Annotation(
            kind: .stepBadge(center: ImagePoint(x: 100, y: 100), number: 1)
        )
        let top = Annotation(
            kind: .stepBadge(center: ImagePoint(x: 105, y: 100), number: 2)
        )
        let doc = CanvasDocument(
            sourceSize: ImageSize(width: 400, height: 300),
            annotations: [bottom, top]
        )

        let hit = HitTester.hitTest(document: doc, at: ImagePoint(x: 102, y: 100), tolerance: 8)
        #expect(hit == .annotation(top.id))
    }
}
