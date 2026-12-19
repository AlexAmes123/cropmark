import CoreGraphics
import CoreText
import CropmarkCore
import Foundation

public struct SampleStudioBundle: Sendable {
    public let sourceImage: CGImage
    public let backingScale: CGFloat
    public let document: CanvasDocument
    public let sourceName: String
}

public enum SampleStudioFactory {
    public static func makeDemoBundle() -> SampleStudioBundle {
        let source = makeDeveloperAppMockupImage(width: 1440, height: 900)
        let doc = makeCuratedDocument(
            width: CGFloat(source.width),
            height: CGFloat(source.height),
            preset: .midnightMesh
        )
        return SampleStudioBundle(
            sourceImage: source,
            backingScale: 2.0,
            document: doc,
            sourceName: "Sample Canvas — Deploy Dashboard"
        )
    }

    public static func renderShowcaseAssets(to outputDir: URL) throws -> [URL] {
        try FileManager.default.createDirectory(
            at: outputDir,
            withIntermediateDirectories: true,
            attributes: nil
        )

        var written: [URL] = []
        let mockup = makeDeveloperAppMockupImage(width: 1440, height: 900)

        // 1. Hero output: Midnight Mesh studio backdrop + annotations + real pixelate redaction
        let heroDoc = makeCuratedDocument(
            width: CGFloat(mockup.width),
            height: CGFloat(mockup.height),
            preset: .midnightMesh
        )
        if let heroImage = DocumentRenderer.render(document: heroDoc, sourceImage: mockup, scale: 1.0),
           let png = ImageExporter.encode(image: heroImage, format: .png, dpi: 144.0) {
            let url = outputDir.appendingPathComponent("hero-editor-output.png")
            try png.write(to: url, options: .atomic)
            written.append(url)
        }

        // 2. Annotations showcase: Sonoma Sunset preset highlighting every major annotation tool
        let annotationsDoc = makeAnnotationsShowcaseDocument(
            width: CGFloat(mockup.width),
            height: CGFloat(mockup.height)
        )
        if let annImage = DocumentRenderer.render(document: annotationsDoc, sourceImage: mockup, scale: 1.0),
           let png = ImageExporter.encode(image: annImage, format: .png, dpi: 144.0) {
            let url = outputDir.appendingPathComponent("annotations-showcase.png")
            try png.write(to: url, options: .atomic)
            written.append(url)
        }

        // 3. App icon preview (512x512 crisp preview)
        if let iconImage = AppIconGenerator.renderIcon(size: 512),
           let png = ImageExporter.encode(image: iconImage, format: .png, dpi: 144.0) {
            let url = outputDir.appendingPathComponent("app-icon-preview.png")
            try png.write(to: url, options: .atomic)
            written.append(url)
        }

        return written
    }

    // MARK: - Curated Annotated Documents

    private static func makeCuratedDocument(
        width: CGFloat,
        height: CGFloat,
        preset: BackdropPreset
    ) -> CanvasDocument {
        var backdrop = BackdropStyle.preset(preset)
        backdrop.padding = 76
        backdrop.cornerRadius = 20
        backdrop.shadowRadius = 42
        backdrop.shadowOpacity = 0.42
        backdrop.insetPadding = 10
        backdrop.insetColor = RGBAColor.pureWhite.withAlpha(0.14)

        let annotations: [Annotation] = [
            // Real pixelate redaction cleanly covering the entire secret token value after '='
            Annotation(
                kind: .redact(
                    rect: ImageRect(x: 634, y: 698, width: 462, height: 48),
                    mode: .pixelate(scale: 16)
                ),
                style: AnnotationStyle(strokeColor: .inkBlack, cornerRadius: 8, hasShadow: false)
            ),
            // Translucent yellow highlight over the latency metric
            Annotation(
                kind: .highlight(points: [
                    ImagePoint(x: 414, y: 266),
                    ImagePoint(x: 590, y: 266)
                ]),
                style: AnnotationStyle(
                    strokeColor: .sunnyYellow,
                    strokeWidth: 34,
                    hasShadow: false,
                    opacity: 0.42
                )
            ),
            // Focus rectangle around the primary deploy latency KPI card
            Annotation(
                kind: .rectangle(rect: ImageRect(x: 382, y: 170, width: 316, height: 186)),
                style: AnnotationStyle(
                    strokeColor: .coralRed,
                    fillColor: nil,
                    strokeWidth: 5,
                    cornerRadius: 16,
                    hasShadow: true
                )
            ),
            // Curved tapered arrow pointing cleanly to the redacted secret token
            Annotation(
                kind: .arrow(
                    start: ImagePoint(x: 1188, y: 774),
                    end: ImagePoint(x: 1104, y: 724),
                    curvature: -26
                ),
                style: AnnotationStyle(
                    strokeColor: .coralRed,
                    strokeWidth: 6.5,
                    hasShadow: true
                )
            ),
            // Numbered step badges
            Annotation(
                kind: .stepBadge(center: ImagePoint(x: 382, y: 170), number: 1),
                style: AnnotationStyle(strokeColor: .coralRed, fontSize: 28, hasShadow: true)
            ),
            Annotation(
                kind: .stepBadge(center: ImagePoint(x: 1204, y: 782), number: 2),
                style: AnnotationStyle(strokeColor: .skyBlue, fontSize: 26, hasShadow: true)
            ),
            // Crisp text pill callout positioned in the clean open space on the right
            Annotation(
                kind: .text(
                    origin: ImagePoint(x: 1034, y: 644),
                    text: "Secret token redacted",
                    maxWidth: 320,
                    backgroundPill: true
                ),
                style: AnnotationStyle(
                    strokeColor: .skyBlue,
                    fontSize: 22,
                    cornerRadius: 10,
                    hasShadow: true
                )
            )
        ]

        return CanvasDocument(
            sourceSize: ImageSize(width: width, height: height),
            backingScale: 2.0,
            cropRect: nil,
            annotations: annotations,
            backdrop: backdrop,
            nextStepNumber: 3
        )
    }

    private static func makeAnnotationsShowcaseDocument(
        width: CGFloat,
        height: CGFloat
    ) -> CanvasDocument {
        var backdrop = BackdropStyle.preset(.sonomaSunset)
        backdrop.padding = 72
        backdrop.cornerRadius = 20
        backdrop.shadowRadius = 40
        backdrop.shadowOpacity = 0.38
        backdrop.insetPadding = 12
        backdrop.insetColor = RGBAColor.pureWhite.withAlpha(0.22)

        let annotations: [Annotation] = [
            // Blur redaction cleanly covering the entire secret token value after '='
            Annotation(
                kind: .redact(
                    rect: ImageRect(x: 634, y: 698, width: 462, height: 48),
                    mode: .blur(radius: 14)
                ),
                style: AnnotationStyle(strokeColor: .inkBlack, cornerRadius: 8, hasShadow: false)
            ),
            // Ellipse around Deploy button
            Annotation(
                kind: .ellipse(rect: ImageRect(x: 1168, y: 84, width: 222, height: 74)),
                style: AnnotationStyle(
                    strokeColor: .emeraldGreen,
                    strokeWidth: 5,
                    hasShadow: true
                )
            ),
            // Curved arrow pointing from status badge to Deploy button
            Annotation(
                kind: .arrow(
                    start: ImagePoint(x: 1030, y: 230),
                    end: ImagePoint(x: 1216, y: 158),
                    curvature: 36
                ),
                style: AnnotationStyle(
                    strokeColor: .amberOrange,
                    strokeWidth: 7,
                    hasShadow: true
                )
            ),
            // Highlight across the main code command
            Annotation(
                kind: .highlight(points: [
                    ImagePoint(x: 416, y: 500),
                    ImagePoint(x: 936, y: 500)
                ]),
                style: AnnotationStyle(
                    strokeColor: .sunnyYellow,
                    strokeWidth: 32,
                    hasShadow: false,
                    opacity: 0.45
                )
            ),
            // Freehand pen underline beneath chart title
            Annotation(
                kind: .pen(points: [
                    ImagePoint(x: 746, y: 222),
                    ImagePoint(x: 828, y: 217),
                    ImagePoint(x: 924, y: 224),
                    ImagePoint(x: 1018, y: 216)
                ]),
                style: AnnotationStyle(
                    strokeColor: .royalViolet,
                    strokeWidth: 6,
                    hasShadow: false
                )
            ),
            Annotation(
                kind: .stepBadge(center: ImagePoint(x: 1018, y: 242), number: 1),
                style: AnnotationStyle(strokeColor: .amberOrange, fontSize: 26, hasShadow: true)
            ),
            Annotation(
                kind: .text(
                    origin: ImagePoint(x: 414, y: 768),
                    text: "Gaussian Blur + Pixelate Redaction",
                    maxWidth: 520,
                    backgroundPill: true
                ),
                style: AnnotationStyle(
                    strokeColor: .inkBlack,
                    fontSize: 24,
                    cornerRadius: 10,
                    hasShadow: true
                )
            )
        ]

        return CanvasDocument(
            sourceSize: ImageSize(width: width, height: height),
            backingScale: 2.0,
            cropRect: nil,
            annotations: annotations,
            backdrop: backdrop,
            nextStepNumber: 2
        )
    }

    // MARK: - Synthetic macOS Developer App Screenshot (Pure CoreGraphics)

    public static func makeDeveloperAppMockupImage(width: Int = 1440, height: Int = 900) -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            fatalError("Failed to allocate CoreGraphics bitmap context for mockup image")
        }

        let w = CGFloat(width)
        let h = CGFloat(height)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // Top-left origin coordinate space (+y downward)
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)

        // Window background (sleek dark macOS developer console)
        ctx.setFillColor(CGColor(red: 0.086, green: 0.094, blue: 0.118, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // Sidebar panel
        let sidebarW: CGFloat = 330
        ctx.setFillColor(CGColor(red: 0.067, green: 0.075, blue: 0.098, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: sidebarW, height: h))

        // Sidebar divider
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.07))
        ctx.fill(CGRect(x: sidebarW, y: 0, width: 1.5, height: h))

        // Top title bar
        let titleBarH: CGFloat = 76
        ctx.setFillColor(CGColor(red: 0.106, green: 0.114, blue: 0.145, alpha: 1.0))
        ctx.fill(CGRect(x: sidebarW + 1.5, y: 0, width: w - sidebarW - 1.5, height: titleBarH))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.07))
        ctx.fill(CGRect(x: 0, y: titleBarH, width: w, height: 1.5))

        // macOS traffic lights
        let trafficColors: [CGColor] = [
            CGColor(red: 1.0, green: 0.373, blue: 0.337, alpha: 1.0),
            CGColor(red: 1.0, green: 0.741, blue: 0.180, alpha: 1.0),
            CGColor(red: 0.153, green: 0.788, blue: 0.247, alpha: 1.0)
        ]
        for (i, color) in trafficColors.enumerated() {
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: 28 + CGFloat(i) * 32, y: 29, width: 18, height: 18))
        }

        drawText("Deploy Studio", at: CGPoint(x: 138, y: 26), fontSize: 22, weight: .bold, color: RGBAColor.pureWhite.withAlpha(0.92), into: ctx)

        // Sidebar navigation items
        let navItems: [(String, Bool)] = [
            ("Overview", true),
            ("Deployments", false),
            ("Edge Functions", false),
            ("Telemetry", false),
            ("Environment Secrets", false),
            ("Audit Logs", false)
        ]
        for (index, item) in navItems.enumerated() {
            let y = 112 + CGFloat(index) * 60
            if item.1 {
                fillRoundedRect(
                    CGRect(x: 20, y: y - 8, width: sidebarW - 40, height: 48),
                    radius: 12,
                    color: CGColor(red: 0.18, green: 0.42, blue: 0.98, alpha: 0.22),
                    into: ctx
                )
                strokeRoundedRect(
                    CGRect(x: 20, y: y - 8, width: sidebarW - 40, height: 48),
                    radius: 12,
                    color: CGColor(red: 0.32, green: 0.58, blue: 1.0, alpha: 0.38),
                    lineWidth: 1.5,
                    into: ctx
                )
            }
            let dotColor = item.1
                ? CGColor(red: 0.35, green: 0.65, blue: 1.0, alpha: 1.0)
                : CGColor(red: 1, green: 1, blue: 1, alpha: 0.28)
            ctx.setFillColor(dotColor)
            ctx.fillEllipse(in: CGRect(x: 42, y: y + 10, width: 10, height: 10))
            drawText(
                item.0,
                at: CGPoint(x: 68, y: y + 4),
                fontSize: 20,
                weight: item.1 ? .semibold : .regular,
                color: item.1 ? .pureWhite : RGBAColor.pureWhite.withAlpha(0.62),
                into: ctx
            )
        }

        // Sidebar bottom status pill
        fillRoundedRect(
            CGRect(x: 22, y: h - 104, width: sidebarW - 44, height: 74),
            radius: 14,
            color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.04),
            into: ctx
        )
        ctx.setFillColor(RGBAColor.emeraldGreen.cgColor)
        ctx.fillEllipse(in: CGRect(x: 42, y: h - 74, width: 12, height: 12))
        drawText("us-west-2 · Healthy", at: CGPoint(x: 66, y: h - 81), fontSize: 18, weight: .semibold, color: .pureWhite, into: ctx)
        drawText("v2.14.0 · arm64", at: CGPoint(x: 66, y: h - 56), fontSize: 15, weight: .regular, color: RGBAColor.pureWhite.withAlpha(0.5), into: ctx)

        // Header bar inside main workspace
        drawText("production / cropmark-edge", at: CGPoint(x: 382, y: 26), fontSize: 20, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.88), into: ctx)

        // Main heading + Primary Deploy button
        drawText("Release Telemetry", at: CGPoint(x: 382, y: 102), fontSize: 32, weight: .bold, color: .pureWhite, into: ctx)
        fillRoundedRect(
            CGRect(x: 1188, y: 98, width: 182, height: 48),
            radius: 12,
            color: RGBAColor.skyBlue.cgColor,
            into: ctx
        )
        drawText("Deploy Now", at: CGPoint(x: 1222, y: 111), fontSize: 19, weight: .bold, color: .pureWhite, into: ctx)

        // KPI Card 1: P95 Latency
        let card1 = CGRect(x: 382, y: 170, width: 316, height: 186)
        fillRoundedRect(card1, radius: 16, color: CGColor(red: 0.125, green: 0.137, blue: 0.176, alpha: 1.0), into: ctx)
        strokeRoundedRect(card1, radius: 16, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.08), lineWidth: 1.5, into: ctx)
        drawText("P95 EDGE LATENCY", at: CGPoint(x: 412, y: 198), fontSize: 14, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.52), into: ctx)
        drawText("18.4 ms", at: CGPoint(x: 412, y: 240), fontSize: 44, weight: .bold, color: .pureWhite, into: ctx)
        drawText("↓ 14.2% vs last release", at: CGPoint(x: 412, y: 306), fontSize: 17, weight: .semibold, color: .emeraldGreen, into: ctx)

        // KPI Card 2: Request throughput sparkline
        let card2 = CGRect(x: 722, y: 170, width: 648, height: 186)
        fillRoundedRect(card2, radius: 16, color: CGColor(red: 0.125, green: 0.137, blue: 0.176, alpha: 1.0), into: ctx)
        strokeRoundedRect(card2, radius: 16, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.08), lineWidth: 1.5, into: ctx)
        drawText("THROUGHPUT · LAST 24H", at: CGPoint(x: 752, y: 196), fontSize: 14, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.52), into: ctx)
        drawText("42,890 req/min", at: CGPoint(x: 1170, y: 192), fontSize: 20, weight: .bold, color: RGBAColor.pureWhite.withAlpha(0.92), into: ctx)

        // Mini bar chart inside Card 2
        let bars: [CGFloat] = [0.42, 0.56, 0.48, 0.65, 0.72, 0.60, 0.78, 0.86, 0.82, 0.91, 0.88, 0.96, 0.84, 0.92, 0.99, 0.90]
        for (idx, level) in bars.enumerated() {
            let barW: CGFloat = 24
            let gap: CGFloat = 13
            let bx = 754 + CGFloat(idx) * (barW + gap)
            let maxH: CGFloat = 92
            let bh = maxH * level
            let by = 330 - bh
            let barColor = idx >= bars.count - 3
                ? RGBAColor.skyBlue.cgColor
                : CGColor(red: 0.34, green: 0.52, blue: 0.96, alpha: 0.45)
            fillRoundedRect(CGRect(x: bx, y: by, width: barW, height: bh), radius: 5, color: barColor, into: ctx)
        }

        // Code & Build Output Card
        let codeCard = CGRect(x: 382, y: 384, width: 988, height: 224)
        fillRoundedRect(codeCard, radius: 16, color: CGColor(red: 0.106, green: 0.114, blue: 0.149, alpha: 1.0), into: ctx)
        strokeRoundedRect(codeCard, radius: 16, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.08), lineWidth: 1.5, into: ctx)
        drawText("BUILD PIPELINE · swift-6.3-arm64", at: CGPoint(x: 412, y: 410), fontSize: 14, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.52), into: ctx)

        let codeLines: [(String, RGBAColor)] = [
            ("$ swift build -c release --disable-sandbox", RGBAColor(red: 0.58, green: 0.82, blue: 1.0)),
            ("✔ Compiled CropmarkCore + CropmarkApp in 2.41s (0 warnings)", .emeraldGreen),
            ("✔ Passed 32/32 unit tests across 6 suites in 0.05s", .emeraldGreen),
            ("→ Signed dist/Cropmark.app (native Retina bundle ready)", RGBAColor.pureWhite.withAlpha(0.84))
        ]
        for (i, line) in codeLines.enumerated() {
            drawText(
                line.0,
                at: CGPoint(x: 414, y: 450 + CGFloat(i) * 36),
                fontSize: 20,
                weight: .mono,
                color: line.1,
                into: ctx
            )
        }

        // Environment Secrets Card (with realistic token string that gets pixelated/blurred in showcase!)
        let secretCard = CGRect(x: 382, y: 634, width: 988, height: 214)
        fillRoundedRect(secretCard, radius: 16, color: CGColor(red: 0.125, green: 0.137, blue: 0.176, alpha: 1.0), into: ctx)
        strokeRoundedRect(secretCard, radius: 16, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.08), lineWidth: 1.5, into: ctx)
        drawText("SIGNING & API CREDENTIALS", at: CGPoint(x: 412, y: 660), fontSize: 14, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.52), into: ctx)

        // Secret row box
        fillRoundedRect(
            CGRect(x: 412, y: 694, width: 928, height: 56),
            radius: 10,
            color: CGColor(red: 0.075, green: 0.082, blue: 0.106, alpha: 1.0),
            into: ctx
        )
        drawText(
            "CROPMARK_PROD_KEY=ck_live_9f8a7c6b5e4d3a2f1c9b8e7d6a5f",
            at: CGPoint(x: 428, y: 711),
            fontSize: 19,
            weight: .mono,
            color: RGBAColor(red: 1.0, green: 0.72, blue: 0.42),
            into: ctx
        )
        drawText("Rotated 2 hours ago · Scoped to release-artifacts", at: CGPoint(x: 414, y: 778), fontSize: 16, weight: .regular, color: RGBAColor.pureWhite.withAlpha(0.55), into: ctx)

        guard let image = ctx.makeImage() else {
            fatalError("Failed to finalize mockup CGImage")
        }
        return image
    }

    // MARK: - CoreGraphics Drawing Primitives

    private enum FontStyle {
        case regular
        case semibold
        case bold
        case mono
    }

    private static func fillRoundedRect(_ rect: CGRect, radius: CGFloat, color: CGColor, into ctx: CGContext) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(color)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func strokeRoundedRect(_ rect: CGRect, radius: CGFloat, color: CGColor, lineWidth: CGFloat, into ctx: CGContext) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(lineWidth)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawText(
        _ string: String,
        at origin: CGPoint,
        fontSize: CGFloat,
        weight: FontStyle,
        color: RGBAColor,
        into ctx: CGContext
    ) {
        let fontName: CFString
        switch weight {
        case .regular: fontName = "HelveticaNeue" as CFString
        case .semibold: fontName = "HelveticaNeue-Medium" as CFString
        case .bold: fontName = "HelveticaNeue-Bold" as CFString
        case .mono: fontName = "Menlo-Regular" as CFString
        }
        let font = CTFontCreateWithName(fontName, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
        ]
        let attrStr = NSAttributedString(string: string, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        let ascent = CTFontGetAscent(font)

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: origin.x, y: origin.y + ascent)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
