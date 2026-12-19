import CoreGraphics
import CropmarkCore
import Foundation
import ImageIO
import Testing

@Suite("DocumentRenderer and ImageExporter")
struct DocumentRendererTests {
    private func makeQuadrantImage(width: Int = 120, height: Int = 120) throws -> CGImage {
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
        // Draw in top-left origin so quadrants are guaranteed:
        // Top-left = Red, Top-right = Green, Bottom-left = Blue, Bottom-right = Yellow
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        let halfW = CGFloat(width) * 0.5
        let halfH = CGFloat(height) * 0.5

        context.setFillColor(RGBAColor(red: 1, green: 0, blue: 0).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: halfW, height: halfH))

        context.setFillColor(RGBAColor(red: 0, green: 1, blue: 0).cgColor)
        context.fill(CGRect(x: halfW, y: 0, width: halfW, height: halfH))

        context.setFillColor(RGBAColor(red: 0, green: 0, blue: 1).cgColor)
        context.fill(CGRect(x: 0, y: halfH, width: halfW, height: halfH))

        context.setFillColor(RGBAColor(red: 1, green: 1, blue: 0).cgColor)
        context.fill(CGRect(x: halfW, y: halfH, width: halfW, height: halfH))

        return try #require(context.makeImage())
    }

    private func makeStripedImage(width: Int = 120, height: Int = 120) throws -> CGImage {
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
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        // Alternating crisp 2px vertical red/blue stripes so pixelate/blur measurably alters pixels
        for x in stride(from: 0, to: width, by: 2) {
            let isEven = (x / 2) % 2 == 0
            context.setFillColor((isEven ? RGBAColor(red: 1, green: 0, blue: 0) : RGBAColor(red: 0, green: 0, blue: 1)).cgColor)
            context.fill(CGRect(x: CGFloat(x), y: 0, width: 2, height: CGFloat(height)))
        }
        return try #require(context.makeImage())
    }

    private func makeWhiteCanvas(width: Int = 300, height: Int = 200) throws -> CGImage {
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
        context.setFillColor(RGBAColor.pureWhite.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    @Test("Preserves top-left orientation pixel-for-pixel without vertical flipping")
    func preservesTopLeftOrientation() throws {
        let source = try makeQuadrantImage(width: 120, height: 120)
        let doc = CanvasDocument(sourceSize: ImageSize(width: 120, height: 120))
        let rendered = try #require(DocumentRenderer.render(document: doc, sourceImage: source))

        #expect(rendered.width == 120)
        #expect(rendered.height == 120)

        let tl = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 15, y: 15)))
        let tr = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 105, y: 15)))
        let bl = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 15, y: 105)))
        let br = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 105, y: 105)))

        #expect(tl.hexString == "#FF0000")
        #expect(tr.hexString == "#00FF00")
        #expect(bl.hexString == "#0000FF")
        #expect(br.hexString == "#FFFF00")
    }

    @Test("Cropping to bottom-right quadrant outputs exact dimensions and yellow pixels")
    func croppingOutputsExactQuadrant() throws {
        let source = try makeQuadrantImage(width: 120, height: 120)
        let doc = CanvasDocument(
            sourceSize: ImageSize(width: 120, height: 120),
            cropRect: ImageRect(x: 60, y: 60, width: 60, height: 60)
        )
        let rendered = try #require(DocumentRenderer.render(document: doc, sourceImage: source))

        #expect(rendered.width == 60)
        #expect(rendered.height == 60)
        let center = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 30, y: 30)))
        #expect(center.hexString == "#FFFF00")
    }

    @Test("Redact pixelate and blur modify pixels inside redact rect while leaving outside untouched")
    func redactModifiesOnlyTargetRegion() throws {
        let source = try makeStripedImage(width: 120, height: 120)
        let redactRect = ImageRect(x: 30, y: 30, width: 60, height: 60)

        for mode in [RedactMode.pixelate(scale: 12), RedactMode.blur(radius: 10)] {
            let redact = Annotation(
                kind: .redact(rect: redactRect, mode: mode),
                style: AnnotationStyle(cornerRadius: 0, hasShadow: false)
            )
            let doc = CanvasDocument(
                sourceSize: ImageSize(width: 120, height: 120),
                annotations: [redact]
            )
            let rendered = try #require(DocumentRenderer.render(document: doc, sourceImage: source))

            // Outside the redact rect, stripes remain untouched
            let outsideEven = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 4, y: 10)))
            let outsideOdd = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 6, y: 10)))
            #expect(outsideEven.hexString == "#FF0000")
            #expect(outsideOdd.hexString == "#0000FF")

            // Inside the redact rect, pixel data genuinely differs from the raw alternating stripes
            var changedCount = 0
            for x in stride(from: 36, to: 84, by: 2) {
                let srcColor = try #require(PixelColorSampler.sample(image: source, at: ImagePoint(x: CGFloat(x), y: 60)))
                let dstColor = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: CGFloat(x), y: 60)))
                if srcColor.hexString != dstColor.hexString {
                    changedCount += 1
                }
            }
            #expect(changedCount > 0)
        }
    }

    @Test("Backdrop padding, aspect ratio, and corner radius produce exact dimensions and styled corners")
    func backdropLayoutAndRendering() throws {
        let source = try makeQuadrantImage(width: 100, height: 100)
        let backdropColor = RGBAColor(red: 0.1, green: 0.2, blue: 0.3)
        let backdrop = BackdropStyle(
            isEnabled: true,
            preset: .paperMinimal,
            fill: .solid(backdropColor),
            padding: 30,
            cornerRadius: 20,
            shadowRadius: 0,
            shadowOpacity: 0,
            aspectRatio: .ratio16x9
        )
        let doc = CanvasDocument(
            sourceSize: ImageSize(width: 100, height: 100),
            backdrop: backdrop
        )

        let layout = doc.outputLayout
        // Base is 160x160; 16:9 expands width to ceil(160 * 16/9) = 285
        #expect(layout.outputSize == ImageSize(width: 285, height: 160))

        let rendered = try #require(DocumentRenderer.render(document: doc, sourceImage: source))
        #expect(rendered.width == 285)
        #expect(rendered.height == 160)

        // Outer canvas corner shows backdrop fill color
        let outerCorner = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 5, y: 5)))
        #expect(outerCorner.hexString == backdropColor.hexString)

        // Screenshot rounded corner pixel at exact screenshotFrame.origin is clipped to backdrop
        let clippedCorner = try #require(
            PixelColorSampler.sample(
                image: rendered,
                at: ImagePoint(x: layout.screenshotFrame.x + 1, y: layout.screenshotFrame.y + 1)
            )
        )
        #expect(clippedCorner.hexString == backdropColor.hexString)

        // Inside screenshot top-left quadrant is still pure red
        let insideRed = try #require(
            PixelColorSampler.sample(
                image: rendered,
                at: ImagePoint(x: layout.screenshotFrame.x + 25, y: layout.screenshotFrame.y + 25)
            )
        )
        #expect(insideRed.hexString == "#FF0000")
    }

    @Test("Annotations render visible pixels at their expected coordinates")
    func annotationsPaintExpectedPixels() throws {
        let source = try makeWhiteCanvas(width: 300, height: 220)
        let annotations: [Annotation] = [
            // Horizontal red arrow across y = 30
            Annotation(
                kind: .arrow(start: ImagePoint(x: 20, y: 30), end: ImagePoint(x: 140, y: 30), curvature: 0),
                style: AnnotationStyle(strokeColor: .coralRed, strokeWidth: 6, hasShadow: false)
            ),
            // Blue rectangle top edge at y = 60, x = 20...120
            Annotation(
                kind: .rectangle(rect: ImageRect(x: 20, y: 60, width: 100, height: 50)),
                style: AnnotationStyle(strokeColor: .skyBlue, strokeWidth: 6, cornerRadius: 0, hasShadow: false)
            ),
            // Green step badge centered at (220, 45)
            Annotation(
                kind: .stepBadge(center: ImagePoint(x: 220, y: 45), number: 1),
                style: AnnotationStyle(strokeColor: .emeraldGreen, fontSize: 24, hasShadow: false)
            ),
            // Yellow highlight across y = 140
            Annotation(
                kind: .highlight(points: [ImagePoint(x: 20, y: 140), ImagePoint(x: 120, y: 140)]),
                style: EditorTool.highlight.defaultStyle
            ),
            // Violet pen line across y = 175
            Annotation(
                kind: .pen(points: [ImagePoint(x: 20, y: 175), ImagePoint(x: 120, y: 175)]),
                style: AnnotationStyle(strokeColor: .royalViolet, strokeWidth: 6, hasShadow: false)
            ),
            // Text pill at (160, 120)
            Annotation(
                kind: .text(origin: ImagePoint(x: 160, y: 120), text: "Hello", maxWidth: 120, backgroundPill: true),
                style: AnnotationStyle(strokeColor: .inkBlack, fontSize: 20, hasShadow: false)
            )
        ]

        let doc = CanvasDocument(
            sourceSize: ImageSize(width: 300, height: 220),
            annotations: annotations
        )
        let rendered = try #require(DocumentRenderer.render(document: doc, sourceImage: source))

        // Arrow shaft midpoint
        let arrowPixel = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 80, y: 30)))
        #expect(arrowPixel.hexString != "#FFFFFF")

        // Rectangle top edge
        let rectEdgePixel = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 70, y: 60)))
        #expect(rectEdgePixel.hexString != "#FFFFFF")

        // Step badge inner disc (slightly off-center to avoid white numeral stroke)
        let badgePixel = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 230, y: 45)))
        #expect(badgePixel.green > 0.6 && badgePixel.red < 0.4)

        // Highlight stroke
        let highlightPixel = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 70, y: 140)))
        #expect(highlightPixel.hexString != "#FFFFFF")

        // Pen stroke
        let penPixel = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 70, y: 175)))
        #expect(penPixel.hexString != "#FFFFFF")

        // Text pill background
        let textPixel = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 168, y: 128)))
        #expect(textPixel.hexString != "#FFFFFF")
    }

    @Test("PNG and JPEG export produce valid decodable bytes with 144 DPI Retina metadata")
    func pngAndJpegExportWithRetinaDPI() throws {
        let source = try makeQuadrantImage(width: 80, height: 60)
        let dpi = ImageExporter.dpi(forBackingScale: 2.0)
        #expect(dpi == 144.0)

        for format in [ExportFormat.png, ExportFormat.jpeg(quality: 0.92)] {
            let data = try #require(ImageExporter.encode(image: source, format: format, dpi: dpi))
            #expect(!data.isEmpty)

            let imageSource = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            let decoded = try #require(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
            #expect(decoded.width == 80)
            #expect(decoded.height == 60)

            let props = try #require(CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any])
            let dpiW = try #require(props[kCGImagePropertyDPIWidth] as? Double)
            let dpiH = try #require(props[kCGImagePropertyDPIHeight] as? Double)
            #expect(abs(dpiW - 144.0) < 0.5)
            #expect(abs(dpiH - 144.0) < 0.5)
        }

        // Verify default filename formatting deterministically
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = 19
        comps.hour = 19
        comps.minute = 40
        comps.second = 12
        let utc = TimeZone(secondsFromGMT: 0)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let date = try #require(calendar.date(from: comps))
        let filename = ImageExporter.defaultFilename(date: date, format: .png, timeZone: utc)
        #expect(filename == "Cropmark 2026-12-19 at 19.40.12.png")
    }

    @Test("Mesh studio preset with inset frame and curved arrow renders cleanly")
    func meshBackdropWithInsetAndCurvedArrow() throws {
        let source = try makeWhiteCanvas(width: 160, height: 120)
        var backdrop = BackdropStyle.preset(.sonomaSunset)
        backdrop.padding = 40
        backdrop.insetPadding = 8
        backdrop.insetColor = .pureWhite

        let curvedArrow = Annotation(
            kind: .arrow(start: ImagePoint(x: 20, y: 60), end: ImagePoint(x: 140, y: 60), curvature: -50),
            style: AnnotationStyle(strokeColor: .inkBlack, strokeWidth: 5, hasShadow: true)
        )
        let doc = CanvasDocument(
            sourceSize: ImageSize(width: 160, height: 120),
            annotations: [curvedArrow],
            backdrop: backdrop
        )

        let layout = doc.outputLayout
        // 160 + 2*8 + 2*40 = 256, 120 + 2*8 + 2*40 = 216
        #expect(layout.outputSize == ImageSize(width: 256, height: 216))

        let rendered = try #require(DocumentRenderer.render(document: doc, sourceImage: source))
        #expect(rendered.width == 256)
        #expect(rendered.height == 216)

        // Backdrop outer corner is colored (non-white, non-transparent)
        let corner = try #require(PixelColorSampler.sample(image: rendered, at: ImagePoint(x: 6, y: 6)))
        #expect(corner.alpha > 0.99)
        #expect(corner.hexString != "#FFFFFF")

        // Apex of curved arrow at (80, 35) in screenshot coordinates is painted dark
        let apexCanvas = ImagePoint(x: layout.screenshotFrame.x + 80, y: layout.screenshotFrame.y + 35)
        let apexPixel = try #require(PixelColorSampler.sample(image: rendered, at: apexCanvas))
        #expect(apexPixel.red < 0.3 && apexPixel.green < 0.3 && apexPixel.blue < 0.3)
    }
}
