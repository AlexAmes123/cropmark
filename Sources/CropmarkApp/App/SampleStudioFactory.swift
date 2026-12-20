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
            sourceName: "Deploy Studio"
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

        if let iconImage = AppIconGenerator.renderIcon(size: 512),
           let png = ImageExporter.encode(image: iconImage, format: .png, dpi: 144.0) {
            let url = outputDir.appendingPathComponent("app-icon-preview.png")
            try png.write(to: url, options: .atomic)
            written.append(url)
        }

        return written
    }

    private static func makeCuratedDocument(
        width: CGFloat,
        height: CGFloat,
        preset: BackdropPreset
    ) -> CanvasDocument {
        var backdrop = BackdropStyle.preset(preset)
        backdrop.padding = 76
        backdrop.cornerRadius = 18
        backdrop.shadowRadius = 46
        backdrop.shadowOpacity = 0.46
        backdrop.insetPadding = 8
        backdrop.insetColor = RGBAColor.pureWhite.withAlpha(0.11)

        let annotations: [Annotation] = [
            Annotation(
                kind: .redact(
                    rect: ImageRect(x: 632, y: 698, width: 468, height: 48),
                    mode: .pixelate(scale: 16)
                ),
                style: AnnotationStyle(strokeColor: .inkBlack, cornerRadius: 8, hasShadow: false)
            ),
            Annotation(
                kind: .highlight(points: [
                    ImagePoint(x: 414, y: 266),
                    ImagePoint(x: 590, y: 266)
                ]),
                style: AnnotationStyle(
                    strokeColor: .sunnyYellow,
                    strokeWidth: 34,
                    hasShadow: false,
                    opacity: 0.36
                )
            ),
            Annotation(
                kind: .rectangle(rect: ImageRect(x: 382, y: 170, width: 316, height: 186)),
                style: AnnotationStyle(
                    strokeColor: .coralRed,
                    fillColor: nil,
                    strokeWidth: 4.5,
                    cornerRadius: 16,
                    hasShadow: true
                )
            ),
            Annotation(
                kind: .arrow(
                    start: ImagePoint(x: 1188, y: 778),
                    end: ImagePoint(x: 1106, y: 724),
                    curvature: -24
                ),
                style: AnnotationStyle(
                    strokeColor: .coralRed,
                    strokeWidth: 6,
                    hasShadow: true
                )
            ),
            Annotation(
                kind: .stepBadge(center: ImagePoint(x: 382, y: 170), number: 1),
                style: AnnotationStyle(strokeColor: .coralRed, fontSize: 26, hasShadow: true)
            ),
            Annotation(
                kind: .stepBadge(center: ImagePoint(x: 1206, y: 786), number: 2),
                style: AnnotationStyle(strokeColor: .skyBlue, fontSize: 25, hasShadow: true)
            ),
            Annotation(
                kind: .text(
                    origin: ImagePoint(x: 1030, y: 642),
                    text: "Secret token redacted",
                    maxWidth: 320,
                    backgroundPill: true
                ),
                style: AnnotationStyle(
                    strokeColor: .skyBlue,
                    fontSize: 20,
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
        backdrop.padding = 74
        backdrop.cornerRadius = 18
        backdrop.shadowRadius = 44
        backdrop.shadowOpacity = 0.40
        backdrop.insetPadding = 9
        backdrop.insetColor = RGBAColor.pureWhite.withAlpha(0.18)

        let annotations: [Annotation] = [
            Annotation(
                kind: .redact(
                    rect: ImageRect(x: 632, y: 698, width: 468, height: 48),
                    mode: .blur(radius: 14)
                ),
                style: AnnotationStyle(strokeColor: .inkBlack, cornerRadius: 8, hasShadow: false)
            ),
            Annotation(
                kind: .ellipse(rect: ImageRect(x: 1172, y: 84, width: 214, height: 74)),
                style: AnnotationStyle(
                    strokeColor: .emeraldGreen,
                    strokeWidth: 4.5,
                    hasShadow: true
                )
            ),
            Annotation(
                kind: .arrow(
                    start: ImagePoint(x: 1076, y: 204),
                    end: ImagePoint(x: 1178, y: 128),
                    curvature: 22
                ),
                style: AnnotationStyle(
                    strokeColor: .amberOrange,
                    strokeWidth: 6.5,
                    hasShadow: true
                )
            ),
            Annotation(
                kind: .highlight(points: [
                    ImagePoint(x: 416, y: 500),
                    ImagePoint(x: 936, y: 500)
                ]),
                style: AnnotationStyle(
                    strokeColor: .sunnyYellow,
                    strokeWidth: 32,
                    hasShadow: false,
                    opacity: 0.38
                )
            ),
            Annotation(
                kind: .pen(points: [
                    ImagePoint(x: 382, y: 149),
                    ImagePoint(x: 472, y: 146),
                    ImagePoint(x: 562, y: 150),
                    ImagePoint(x: 648, y: 145)
                ]),
                style: AnnotationStyle(
                    strokeColor: .royalViolet,
                    strokeWidth: 4.5,
                    hasShadow: false
                )
            ),
            Annotation(
                kind: .stepBadge(center: ImagePoint(x: 1054, y: 206), number: 1),
                style: AnnotationStyle(strokeColor: .amberOrange, fontSize: 24, hasShadow: true)
            ),
            Annotation(
                kind: .text(
                    origin: ImagePoint(x: 996, y: 766),
                    text: "Gaussian blur + pixelate",
                    maxWidth: 380,
                    backgroundPill: true
                ),
                style: AnnotationStyle(
                    strokeColor: .inkBlack,
                    fontSize: 20,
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

        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)

        ctx.setFillColor(CGColor(red: 0.059, green: 0.063, blue: 0.075, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        let sidebarW: CGFloat = 330
        ctx.setFillColor(CGColor(red: 0.047, green: 0.051, blue: 0.063, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: sidebarW, height: h))

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.065))
        ctx.fill(CGRect(x: sidebarW, y: 0, width: 1.0, height: h))

        let titleBarH: CGFloat = 76
        ctx.setFillColor(CGColor(red: 0.071, green: 0.075, blue: 0.090, alpha: 1.0))
        ctx.fill(CGRect(x: sidebarW + 1.0, y: 0, width: w - sidebarW - 1.0, height: titleBarH))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.065))
        ctx.fill(CGRect(x: 0, y: titleBarH, width: w, height: 1.0))

        let trafficColors: [CGColor] = [
            CGColor(red: 0.96, green: 0.37, blue: 0.34, alpha: 0.95),
            CGColor(red: 0.96, green: 0.72, blue: 0.22, alpha: 0.95),
            CGColor(red: 0.24, green: 0.77, blue: 0.35, alpha: 0.95)
        ]
        for (i, color) in trafficColors.enumerated() {
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: 28 + CGFloat(i) * 28, y: 30, width: 16, height: 16))
        }

        drawText("Deploy Studio", at: CGPoint(x: 128, y: 26), fontSize: 21, weight: .bold, color: RGBAColor.pureWhite.withAlpha(0.92), into: ctx)

        let navItems: [(String, Bool)] = [
            ("Overview", true),
            ("Deployments", false),
            ("Edge Functions", false),
            ("Telemetry", false),
            ("Environment Secrets", false),
            ("Audit Logs", false)
        ]
        for (index, item) in navItems.enumerated() {
            let y = 112 + CGFloat(index) * 56
            if item.1 {
                fillRoundedRect(
                    CGRect(x: 20, y: y - 7, width: sidebarW - 40, height: 46),
                    radius: 10,
                    color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.075),
                    into: ctx
                )
                strokeRoundedRect(
                    CGRect(x: 20, y: y - 7, width: sidebarW - 40, height: 46),
                    radius: 10,
                    color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.10),
                    lineWidth: 1.0,
                    into: ctx
                )
                fillRoundedRect(
                    CGRect(x: 26, y: y + 6, width: 3.5, height: 20),
                    radius: 2,
                    color: RGBAColor.coralRed.cgColor,
                    into: ctx
                )
            }
            drawText(
                item.0,
                at: CGPoint(x: 44, y: y + 4),
                fontSize: 19,
                weight: item.1 ? .semibold : .regular,
                color: item.1 ? .pureWhite : RGBAColor.pureWhite.withAlpha(0.56),
                into: ctx
            )
        }

        fillRoundedRect(
            CGRect(x: 20, y: h - 104, width: sidebarW - 40, height: 74),
            radius: 12,
            color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.035),
            into: ctx
        )
        strokeRoundedRect(
            CGRect(x: 20, y: h - 104, width: sidebarW - 40, height: 74),
            radius: 12,
            color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.07),
            lineWidth: 1.0,
            into: ctx
        )
        ctx.setFillColor(RGBAColor.emeraldGreen.cgColor)
        ctx.fillEllipse(in: CGRect(x: 38, y: h - 75, width: 10, height: 10))
        drawText("us-west-2 · Healthy", at: CGPoint(x: 58, y: h - 82), fontSize: 17, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.92), into: ctx)
        drawText("v2.14.0 · arm64", at: CGPoint(x: 58, y: h - 56), fontSize: 14.5, weight: .regular, color: RGBAColor.pureWhite.withAlpha(0.46), into: ctx)

        drawText("production / cropmark-edge", at: CGPoint(x: 382, y: 26), fontSize: 19, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.84), into: ctx)

        drawText("Release Telemetry", at: CGPoint(x: 382, y: 102), fontSize: 31, weight: .bold, color: .pureWhite, into: ctx)
        fillRoundedRect(
            CGRect(x: 1192, y: 98, width: 178, height: 46),
            radius: 23,
            color: CGColor(red: 0.957, green: 0.961, blue: 0.969, alpha: 1.0),
            into: ctx
        )
        drawText("Deploy Now", at: CGPoint(x: 1226, y: 110), fontSize: 18, weight: .semibold, color: RGBAColor(red: 0.059, green: 0.067, blue: 0.082), into: ctx)

        let card1 = CGRect(x: 382, y: 170, width: 316, height: 186)
        fillRoundedRect(card1, radius: 14, color: CGColor(red: 0.086, green: 0.094, blue: 0.114, alpha: 1.0), into: ctx)
        strokeRoundedRect(card1, radius: 14, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.07), lineWidth: 1.0, into: ctx)
        drawText("P95 EDGE LATENCY", at: CGPoint(x: 412, y: 198), fontSize: 13.5, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.46), into: ctx)
        drawText("18.4 ms", at: CGPoint(x: 412, y: 240), fontSize: 44, weight: .bold, color: .pureWhite, into: ctx)
        drawText("↓ 14.2% vs last release", at: CGPoint(x: 412, y: 306), fontSize: 16.5, weight: .semibold, color: .emeraldGreen, into: ctx)

        let card2 = CGRect(x: 722, y: 170, width: 648, height: 186)
        fillRoundedRect(card2, radius: 14, color: CGColor(red: 0.086, green: 0.094, blue: 0.114, alpha: 1.0), into: ctx)
        strokeRoundedRect(card2, radius: 14, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.07), lineWidth: 1.0, into: ctx)
        drawText("THROUGHPUT · LAST 24H", at: CGPoint(x: 752, y: 196), fontSize: 13.5, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.46), into: ctx)
        drawText("42,890 req/min", at: CGPoint(x: 1178, y: 192), fontSize: 19, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.88), into: ctx)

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
                : CGColor(red: 1, green: 1, blue: 1, alpha: 0.16)
            fillRoundedRect(CGRect(x: bx, y: by, width: barW, height: bh), radius: 5, color: barColor, into: ctx)
        }

        let codeCard = CGRect(x: 382, y: 384, width: 988, height: 224)
        fillRoundedRect(codeCard, radius: 14, color: CGColor(red: 0.071, green: 0.078, blue: 0.094, alpha: 1.0), into: ctx)
        strokeRoundedRect(codeCard, radius: 14, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.07), lineWidth: 1.0, into: ctx)
        drawText("BUILD PIPELINE · swift-6.3-arm64", at: CGPoint(x: 412, y: 410), fontSize: 13.5, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.46), into: ctx)

        let codeLines: [(String, RGBAColor)] = [
            ("$ swift build -c release --disable-sandbox", RGBAColor(red: 0.58, green: 0.80, blue: 0.98)),
            ("✔ Compiled CropmarkCore + CropmarkApp in 2.41s (0 warnings)", .emeraldGreen),
            ("✔ Passed 32/32 unit tests across 6 suites in 0.05s", .emeraldGreen),
            ("→ Signed dist/Cropmark.app (native Retina bundle ready)", RGBAColor.pureWhite.withAlpha(0.80))
        ]
        for (i, line) in codeLines.enumerated() {
            drawText(
                line.0,
                at: CGPoint(x: 414, y: 450 + CGFloat(i) * 36),
                fontSize: 19.5,
                weight: .mono,
                color: line.1,
                into: ctx
            )
        }

        let secretCard = CGRect(x: 382, y: 634, width: 988, height: 214)
        fillRoundedRect(secretCard, radius: 14, color: CGColor(red: 0.086, green: 0.094, blue: 0.114, alpha: 1.0), into: ctx)
        strokeRoundedRect(secretCard, radius: 14, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.07), lineWidth: 1.0, into: ctx)
        drawText("SIGNING & API CREDENTIALS", at: CGPoint(x: 412, y: 660), fontSize: 13.5, weight: .semibold, color: RGBAColor.pureWhite.withAlpha(0.46), into: ctx)

        fillRoundedRect(
            CGRect(x: 412, y: 694, width: 928, height: 56),
            radius: 10,
            color: CGColor(red: 0.047, green: 0.051, blue: 0.067, alpha: 1.0),
            into: ctx
        )
        strokeRoundedRect(
            CGRect(x: 412, y: 694, width: 928, height: 56),
            radius: 10,
            color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.06),
            lineWidth: 1.0,
            into: ctx
        )
        drawText(
            "CROPMARK_PROD_KEY=ck_live_9f8a7c6b5e4d3a2f1c9b8e7d6a5f",
            at: CGPoint(x: 428, y: 711),
            fontSize: 19,
            weight: .mono,
            color: RGBAColor(red: 0.96, green: 0.72, blue: 0.44),
            into: ctx
        )
        drawText("Rotated 2 hours ago · Scoped to release-artifacts", at: CGPoint(x: 414, y: 778), fontSize: 15.5, weight: .regular, color: RGBAColor.pureWhite.withAlpha(0.48), into: ctx)

        guard let image = ctx.makeImage() else {
            fatalError("Failed to finalize mockup CGImage")
        }
        return image
    }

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
        let font: CTFont
        switch weight {
        case .regular: font = Annotation.makeUIFont(size: fontSize, weight: 0.0)
        case .semibold: font = Annotation.makeUIFont(size: fontSize, weight: 0.23)
        case .bold: font = Annotation.makeUIFont(size: fontSize, weight: 0.40)
        case .mono: font = CTFontCreateWithName("Menlo-Regular" as CFString, fontSize, nil)
        }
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
