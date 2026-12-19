import CoreGraphics
import CropmarkCore
import Testing

@Suite("CaptureSessionState")
struct CaptureSessionStateTests {
    private let displayBounds = ImageRect(x: 0, y: 0, width: 1440, height: 900)

    private func makeFourQuadrantImage(width: Int = 40, height: Int = 40) throws -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        // Flip to top-left origin so drawing matches top-left pixel coordinates
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        let halfW = CGFloat(width) * 0.5
        let halfH = CGFloat(height) * 0.5

        // Top-left: Red (#FF0000)
        context.setFillColor(RGBAColor(red: 1, green: 0, blue: 0).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: halfW, height: halfH))
        // Top-right: Green (#00FF00)
        context.setFillColor(RGBAColor(red: 0, green: 1, blue: 0).cgColor)
        context.fill(CGRect(x: halfW, y: 0, width: halfW, height: halfH))
        // Bottom-left: Blue (#0000FF)
        context.setFillColor(RGBAColor(red: 0, green: 0, blue: 1).cgColor)
        context.fill(CGRect(x: 0, y: halfH, width: halfW, height: halfH))
        // Bottom-right: Yellow (#FFFF00)
        context.setFillColor(RGBAColor(red: 1, green: 1, blue: 0).cgColor)
        context.fill(CGRect(x: halfW, y: halfH, width: halfW, height: halfH))

        return try #require(context.makeImage())
    }

    @Test("Region drag selects exact normalized rectangle")
    func regionDragSelection() {
        var state = CaptureSessionState(displayBounds: displayBounds)
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDown(at: ImagePoint(x: 300, y: 250)))
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDragged(to: ImagePoint(x: 100, y: 120)))
        #expect(state.activeSelectionRect == ImageRect(x: 100, y: 120, width: 200, height: 130))

        state = CaptureSessionReducer.reduce(state: state, action: .mouseUp(at: ImagePoint(x: 100, y: 120)))
        #expect(state.result == .region(ImageRect(x: 100, y: 120, width: 200, height: 130)))
    }

    @Test("Holding Space mid-drag repositions the selection box while preserving exact size")
    func spaceBarRepositionMidDrag() {
        var state = CaptureSessionState(displayBounds: displayBounds)
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDown(at: ImagePoint(x: 100, y: 100)))
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDragged(to: ImagePoint(x: 340, y: 260)))
        #expect(state.activeSelectionRect == ImageRect(x: 100, y: 100, width: 240, height: 160))

        // Press Space -> enter repositioning mode
        state = CaptureSessionReducer.reduce(state: state, action: .spaceDown)
        if case let .repositioning(rect, _) = state.phase {
            #expect(rect == ImageRect(x: 100, y: 100, width: 240, height: 160))
        } else {
            Issue.record("Expected repositioning phase after spaceDown")
        }

        // Drag cursor by (+150, +90) -> rect slides without changing size
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDragged(to: ImagePoint(x: 490, y: 350)))
        #expect(state.activeSelectionRect == ImageRect(x: 250, y: 190, width: 240, height: 160))

        // Release Space -> seamlessly returns to selecting with same rect
        state = CaptureSessionReducer.reduce(state: state, action: .spaceUp)
        #expect(state.activeSelectionRect == ImageRect(x: 250, y: 190, width: 240, height: 160))

        // Continue resizing slightly by dragging bottom-right corner (+10, +20)
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDragged(to: ImagePoint(x: 500, y: 370)))
        state = CaptureSessionReducer.reduce(state: state, action: .mouseUp(at: ImagePoint(x: 500, y: 370)))
        #expect(state.result == .region(ImageRect(x: 250, y: 190, width: 250, height: 180)))
    }

    @Test("Holding Shift locks region drag to a 1:1 square")
    func shiftSquareLockSelection() {
        var state = CaptureSessionState(displayBounds: displayBounds)
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDown(at: ImagePoint(x: 200, y: 200), shiftPressed: true))
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDragged(to: ImagePoint(x: 380, y: 270), shiftPressed: true))
        #expect(state.activeSelectionRect == ImageRect(x: 200, y: 200, width: 180, height: 180))

        state = CaptureSessionReducer.reduce(state: state, action: .mouseUp(at: ImagePoint(x: 380, y: 270), shiftPressed: true))
        #expect(state.result == .region(ImageRect(x: 200, y: 200, width: 180, height: 180)))
    }

    @Test("Space before drag toggles window hover mode and click selects topmost window")
    func windowHoverAndClickSelection() {
        let frontWindow = WindowCandidate(
            id: 101,
            title: "Terminal",
            ownerName: "Terminal",
            frame: ImageRect(x: 200, y: 150, width: 500, height: 400)
        )
        let backWindow = WindowCandidate(
            id: 102,
            title: "Browser",
            ownerName: "Safari",
            frame: ImageRect(x: 100, y: 100, width: 900, height: 700)
        )
        var state = CaptureSessionState(
            displayBounds: displayBounds,
            windows: [frontWindow, backWindow],
            cursorLocation: ImagePoint(x: 300, y: 300)
        )

        state = CaptureSessionReducer.reduce(state: state, action: .spaceDown)
        #expect(state.phase == .windowHover(frontWindow))

        // Move to area covered only by backWindow
        state = CaptureSessionReducer.reduce(state: state, action: .mouseMoved(to: ImagePoint(x: 800, y: 500)))
        #expect(state.phase == .windowHover(backWindow))

        // Click selects backWindow
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDown(at: ImagePoint(x: 800, y: 500)))
        state = CaptureSessionReducer.reduce(state: state, action: .mouseUp(at: ImagePoint(x: 800, y: 500)))
        #expect(state.result == .window(backWindow))
    }

    @Test("Accidental tiny click smaller than 4x4 cancels selection")
    func tinyClickCancelsSelection() {
        var state = CaptureSessionState(displayBounds: displayBounds)
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDown(at: ImagePoint(x: 500, y: 500)))
        state = CaptureSessionReducer.reduce(state: state, action: .mouseUp(at: ImagePoint(x: 502, y: 501)))
        #expect(state.result == .cancelled)
    }

    @Test("PixelColorSampler accurately reads top-left oriented pixels and hex values")
    func pixelColorSamplingAccuracy() throws {
        let image = try makeFourQuadrantImage(width: 40, height: 40)

        let topLeft = try #require(PixelColorSampler.sample(image: image, at: ImagePoint(x: 5, y: 5)))
        #expect(topLeft.hexString == "#FF0000")

        let topRight = try #require(PixelColorSampler.sample(image: image, at: ImagePoint(x: 35, y: 5)))
        #expect(topRight.hexString == "#00FF00")

        let bottomLeft = try #require(PixelColorSampler.sample(image: image, at: ImagePoint(x: 5, y: 35)))
        #expect(bottomLeft.hexString == "#0000FF")

        let bottomRight = try #require(PixelColorSampler.sample(image: image, at: ImagePoint(x: 35, y: 35)))
        #expect(bottomRight.hexString == "#FFFF00")

        #expect(PixelColorSampler.sample(image: image, at: ImagePoint(x: -1, y: 5)) == nil)
        #expect(PixelColorSampler.sample(image: image, at: ImagePoint(x: 40, y: 5)) == nil)
    }

    @Test("Escape cancels active capture and repositioning clamps inside display bounds")
    func escapeCancelsAndRepositionClampsToBounds() {
        var state = CaptureSessionState(displayBounds: displayBounds)
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDown(at: ImagePoint(x: 100, y: 100)))
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDragged(to: ImagePoint(x: 300, y: 250)))
        state = CaptureSessionReducer.reduce(state: state, action: .spaceDown)
        // Drag far past bottom-right corner of display
        state = CaptureSessionReducer.reduce(state: state, action: .mouseDragged(to: ImagePoint(x: 2000, y: 1500)))
        let rect = state.activeSelectionRect
        #expect(rect?.width == 200)
        #expect(rect?.height == 150)
        #expect(rect?.maxX == displayBounds.maxX)
        #expect(rect?.maxY == displayBounds.maxY)

        state = CaptureSessionReducer.reduce(state: state, action: .escapePressed)
        #expect(state.result == .cancelled)
        #expect(state.phase == .idle)
    }
}
