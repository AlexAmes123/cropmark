import CoreGraphics
import CoreImage
import CoreText
import Foundation

private final class SendableCIContext: @unchecked Sendable {
    let context: CIContext

    init() {
        self.context = CIContext(options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any,
            .cacheIntermediates: false
        ])
    }
}

public enum DocumentRenderer {
    private static let sharedCI = SendableCIContext()

    public static func render(
        document: CanvasDocument,
        sourceImage: CGImage,
        scale: CGFloat = 1.0
    ) -> CGImage? {
        let safeScale = max(0.1, scale)
        let layout = document.outputLayout
        let pixelWidth = max(1, Int((layout.outputSize.width * safeScale).rounded()))
        let pixelHeight = max(1, Int((layout.outputSize.height * safeScale).rounded()))

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.interpolationQuality = .high
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        context.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))

        context.translateBy(x: 0, y: CGFloat(pixelHeight))
        context.scaleBy(x: safeScale, y: -safeScale)

        draw(document: document, sourceImage: sourceImage, into: context)
        return context.makeImage()
    }

    public static func draw(
        document: CanvasDocument,
        sourceImage: CGImage,
        into context: CGContext
    ) {
        let layout = document.outputLayout
        let croppedImage = cropImage(sourceImage, cropRect: document.effectiveCropRect)
        let canvasRect = CGRect(origin: .zero, size: layout.outputSize.cgSize)

        if document.backdrop.isEnabled {
            drawBackdropFill(document.backdrop.fill, in: canvasRect, into: context)
            drawCardShadow(
                frame: layout.insetFrame.cgRect,
                cornerRadius: document.backdrop.cornerRadius + document.backdrop.insetPadding,
                shadowRadius: document.backdrop.shadowRadius,
                shadowOpacity: document.backdrop.shadowOpacity,
                into: context
            )
            if document.backdrop.insetPadding > 0 {
                let insetColor = document.backdrop.insetColor ?? RGBAColor.pureWhite.withAlpha(0.18)
                let insetRadius = document.backdrop.cornerRadius + document.backdrop.insetPadding * 0.5
                let insetPath = roundedRectPath(in: layout.insetFrame.cgRect, radius: insetRadius)
                context.saveGState()
                context.addPath(insetPath)
                context.setFillColor(insetColor.cgColor)
                context.fillPath()
                context.restoreGState()

                context.saveGState()
                let borderRect = layout.insetFrame.cgRect.insetBy(dx: 0.5, dy: 0.5)
                let borderPath = roundedRectPath(in: borderRect, radius: max(0, insetRadius - 0.5))
                context.addPath(borderPath)
                context.setStrokeColor(RGBAColor.pureWhite.withAlpha(0.20).cgColor)
                context.setLineWidth(1.0)
                context.strokePath()
                context.restoreGState()
            }
        }

        let screenshotRect = layout.screenshotFrame.cgRect
        let clipRadius = document.backdrop.isEnabled ? document.backdrop.cornerRadius : 0

        context.saveGState()
        if clipRadius > 0 {
            context.addPath(roundedRectPath(in: screenshotRect, radius: clipRadius))
            context.clip()
        } else {
            context.clip(to: screenshotRect)
        }
        drawImageUpright(croppedImage, in: screenshotRect, into: context)
        context.restoreGState()

        if document.backdrop.isEnabled, clipRadius > 0 {
            context.saveGState()
            context.addPath(roundedRectPath(in: screenshotRect.insetBy(dx: 0.5, dy: 0.5), radius: max(0, clipRadius - 0.5)))
            context.setStrokeColor(RGBAColor.pureWhite.withAlpha(0.14).cgColor)
            context.setLineWidth(1.0)
            context.strokePath()
            context.restoreGState()
        }

        drawAnnotations(
            document.annotations,
            inScreenshotFrame: layout.screenshotFrame,
            croppedImage: croppedImage,
            clipRadius: clipRadius,
            into: context
        )
    }

    public static func drawAnnotations(
        _ annotations: [Annotation],
        inScreenshotFrame frame: ImageRect,
        croppedImage: CGImage,
        clipRadius: CGFloat = 0,
        into context: CGContext
    ) {
        guard !annotations.isEmpty else { return }

        context.saveGState()
        context.translateBy(x: frame.x, y: frame.y)

        for annotation in annotations {
            switch annotation.kind {
            case let .redact(rect, mode):
                context.saveGState()
                let localBounds = CGRect(origin: .zero, size: frame.size.cgSize)
                if clipRadius > 0 {
                    context.addPath(roundedRectPath(in: localBounds, radius: clipRadius))
                    context.clip()
                } else {
                    context.clip(to: localBounds)
                }
                drawRedact(
                    rect: rect,
                    mode: mode,
                    style: annotation.style,
                    croppedImage: croppedImage,
                    screenshotSize: frame.size,
                    into: context
                )
                context.restoreGState()

            case let .highlight(points):
                drawHighlight(points: points, style: annotation.style, into: context)

            case let .pen(points):
                drawPen(points: points, style: annotation.style, into: context)

            case let .rectangle(rect):
                drawRectangle(rect: rect, style: annotation.style, into: context)

            case let .ellipse(rect):
                drawEllipse(rect: rect, style: annotation.style, into: context)

            case let .arrow(start, end, curvature):
                drawArrow(start: start, end: end, curvature: curvature, style: annotation.style, into: context)

            case let .stepBadge(center, number):
                drawStepBadge(center: center, number: number, annotation: annotation, into: context)

            case let .text(origin, text, maxWidth, backgroundPill):
                drawText(
                    origin: origin,
                    text: text,
                    maxWidth: maxWidth,
                    backgroundPill: backgroundPill,
                    style: annotation.style,
                    into: context
                )
            }
        }

        context.restoreGState()
    }

    public static func cropImage(_ sourceImage: CGImage, cropRect: ImageRect) -> CGImage {
        let imgW = sourceImage.width
        let imgH = sourceImage.height
        let norm = cropRect.normalized

        let x = max(0, min(imgW - 1, Int(norm.x.rounded(.down))))
        let y = max(0, min(imgH - 1, Int(norm.y.rounded(.down))))
        let maxW = max(1, imgW - x)
        let maxH = max(1, imgH - y)
        let w = max(1, min(maxW, Int(norm.width.rounded())))
        let h = max(1, min(maxH, Int(norm.height.rounded())))

        if x == 0, y == 0, w == imgW, h == imgH {
            return sourceImage
        }
        return sourceImage.cropping(to: CGRect(x: x, y: y, width: w, height: h)) ?? sourceImage
    }

    public static func drawImageUpright(_ image: CGImage, in rect: CGRect, into context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    private static func drawBackdropFill(_ fill: BackdropFill, in rect: CGRect, into context: CGContext) {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        switch fill {
        case .none:
            break

        case let .solid(color):
            context.saveGState()
            context.setFillColor(color.cgColor)
            context.fill(rect)
            context.restoreGState()

        case let .linearGradient(start, end, angleDegrees):
            drawLinearGradient(colors: [start, end], angleDegrees: angleDegrees, in: rect, colorSpace: colorSpace, into: context)

        case let .meshStyle(stops, angleDegrees):
            let effectiveStops = stops.isEmpty ? [RGBAColor.inkBlack, RGBAColor.skyBlue] : stops
            drawLinearGradient(colors: effectiveStops, angleDegrees: angleDegrees, in: rect, colorSpace: colorSpace, into: context)

            let lobes: [(center: CGPoint, color: RGBAColor, radiusScale: CGFloat, opacity: CGFloat)] = [
                (
                    CGPoint(x: rect.minX + rect.width * 0.18, y: rect.minY + rect.height * 0.22),
                    effectiveStops.first ?? .pureWhite,
                    0.75,
                    0.36
                ),
                (
                    CGPoint(x: rect.minX + rect.width * 0.84, y: rect.minY + rect.height * 0.78),
                    effectiveStops.last ?? .skyBlue,
                    0.8,
                    0.38
                ),
                (
                    CGPoint(x: rect.minX + rect.width * 0.76, y: rect.minY + rect.height * 0.2),
                    effectiveStops[effectiveStops.count / 2],
                    0.58,
                    0.28
                )
            ]

            let maxDim = max(rect.width, rect.height)
            for lobe in lobes {
                let colors = [
                    lobe.color.withAlpha(lobe.opacity).cgColor,
                    lobe.color.withAlpha(0.0).cgColor
                ] as CFArray
                if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                    context.saveGState()
                    context.clip(to: rect)
                    context.drawRadialGradient(
                        gradient,
                        startCenter: lobe.center,
                        startRadius: 0,
                        endCenter: lobe.center,
                        endRadius: maxDim * lobe.radiusScale,
                        options: [.drawsAfterEndLocation]
                    )
                    context.restoreGState()
                }
            }

            let vignetteColors = [
                CGColor(red: 0, green: 0, blue: 0, alpha: 0.0),
                CGColor(red: 0, green: 0, blue: 0, alpha: 0.18)
            ] as CFArray
            if let vignette = CGGradient(colorsSpace: colorSpace, colors: vignetteColors, locations: [0.35, 1.0]) {
                let center = CGPoint(x: rect.midX, y: rect.midY)
                let endRadius = hypot(rect.width, rect.height) * 0.56
                context.saveGState()
                context.clip(to: rect)
                context.drawRadialGradient(
                    vignette,
                    startCenter: center,
                    startRadius: 0,
                    endCenter: center,
                    endRadius: endRadius,
                    options: [.drawsAfterEndLocation]
                )
                context.restoreGState()
            }
        }
    }

    private static func drawLinearGradient(
        colors: [RGBAColor],
        angleDegrees: Double,
        in rect: CGRect,
        colorSpace: CGColorSpace,
        into context: CGContext
    ) {
        guard !colors.isEmpty else { return }
        if colors.count == 1 {
            context.saveGState()
            context.setFillColor(colors[0].cgColor)
            context.fill(rect)
            context.restoreGState()
            return
        }

        let radians = CGFloat(angleDegrees) * .pi / 180.0
        let dx = cos(radians)
        let dy = sin(radians)
        let halfDiag = hypot(rect.width, rect.height) * 0.5
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let start = CGPoint(x: center.x - dx * halfDiag, y: center.y - dy * halfDiag)
        let end = CGPoint(x: center.x + dx * halfDiag, y: center.y + dy * halfDiag)

        let cgColors = colors.map(\.cgColor) as CFArray
        let step = 1.0 / CGFloat(colors.count - 1)
        let locations = (0..<colors.count).map { CGFloat($0) * step }

        guard let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: locations) else {
            return
        }
        context.saveGState()
        context.clip(to: rect)
        context.drawLinearGradient(
            gradient,
            start: start,
            end: end,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        context.restoreGState()
    }

    private static func drawCardShadow(
        frame: CGRect,
        cornerRadius: CGFloat,
        shadowRadius: CGFloat,
        shadowOpacity: CGFloat,
        into context: CGContext
    ) {
        guard shadowRadius > 0, shadowOpacity > 0 else { return }
        let path = roundedRectPath(in: frame, radius: cornerRadius)

        let layers: [(offsetY: CGFloat, blur: CGFloat, opacityScale: CGFloat)] = [
            (shadowRadius * 0.48, shadowRadius * 1.35, 0.56),
            (shadowRadius * 0.22, shadowRadius * 0.55, 0.42),
            (max(1, shadowRadius * 0.05), max(3, shadowRadius * 0.14), 0.36)
        ]

        for layer in layers {
            context.saveGState()
            context.setShadow(
                offset: CGSize(width: 0, height: -layer.offsetY),
                blur: layer.blur,
                color: RGBAColor(red: 0, green: 0, blue: 0, alpha: shadowOpacity * layer.opacityScale).cgColor
            )
            context.addPath(path)
            context.setFillColor(RGBAColor(red: 0, green: 0, blue: 0, alpha: 1).cgColor)
            context.fillPath()
            context.restoreGState()
        }
    }

    private static func drawRedact(
        rect: ImageRect,
        mode: RedactMode,
        style: AnnotationStyle,
        croppedImage: CGImage,
        screenshotSize: ImageSize,
        into context: CGContext
    ) {
        let norm = rect.normalized
        guard norm.width >= 1, norm.height >= 1 else { return }

        let bounds = ImageRect(origin: .zero, size: screenshotSize)
        let clamped = norm.clamped(to: bounds)
        guard clamped.width >= 1, clamped.height >= 1 else { return }

        let scaleX = CGFloat(croppedImage.width) / max(1, screenshotSize.width)
        let scaleY = CGFloat(croppedImage.height) / max(1, screenshotSize.height)

        let rx = max(0, Int((clamped.x * scaleX).rounded(.down)))
        let ry = max(0, Int((clamped.y * scaleY).rounded(.down)))
        let rw = max(1, min(croppedImage.width - rx, Int((clamped.width * scaleX).rounded(.up))))
        let rh = max(1, min(croppedImage.height - ry, Int((clamped.height * scaleY).rounded(.up))))
        guard rw > 0, rh > 0 else { return }

        let pad: Int
        switch mode {
        case let .pixelate(scale):
            pad = max(8, Int(ceil(scale * 2)))
        case let .blur(radius):
            pad = max(8, Int(ceil(radius * 3)))
        }

        let px = max(0, rx - pad)
        let py = max(0, ry - pad)
        let pMaxX = min(croppedImage.width, rx + rw + pad)
        let pMaxY = min(croppedImage.height, ry + rh + pad)
        let pw = max(1, pMaxX - px)
        let ph = max(1, pMaxY - py)

        guard let patchImage = croppedImage.cropping(to: CGRect(x: px, y: py, width: pw, height: ph)) else {
            return
        }

        let inputCI = CIImage(cgImage: patchImage).clampedToExtent()
        let filteredCI: CIImage?

        switch mode {
        case let .pixelate(scale):
            let filter = CIFilter(name: "CIPixellate")
            filter?.setValue(inputCI, forKey: kCIInputImageKey)
            filter?.setValue(max(2.0, scale), forKey: kCIInputScaleKey)
            filter?.setValue(CIVector(x: CGFloat(pw) * 0.5, y: CGFloat(ph) * 0.5), forKey: kCIInputCenterKey)
            filteredCI = filter?.outputImage

        case let .blur(radius):
            let filter = CIFilter(name: "CIGaussianBlur")
            filter?.setValue(inputCI, forKey: kCIInputImageKey)
            filter?.setValue(max(1.0, radius), forKey: kCIInputRadiusKey)
            filteredCI = filter?.outputImage
        }

        let localX = CGFloat(rx - px)
        let localTopY = CGFloat(ry - py)
        // Convert top-left offset inside patch into CoreImage's bottom-left coordinates.
        let ciY = CGFloat(ph) - localTopY - CGFloat(rh)
        let targetCIRect = CGRect(x: localX, y: ciY, width: CGFloat(rw), height: CGFloat(rh))

        let redactedCG: CGImage?
        if let outputCI = filteredCI?.cropped(to: targetCIRect),
           let ciRendered = sharedCI.context.createCGImage(outputCI, from: targetCIRect) {
            redactedCG = ciRendered
        } else {
            // Headless / sandboxed environments may lack GPU/IOSurface access for CIContext.
            // Fall back to deterministic CPU pixelation or 3-pass Gaussian blur on the patch.
            redactedCG = cpuRedact(
                patchImage: patchImage,
                cropInPatch: CGRect(x: rx - px, y: ry - py, width: rw, height: rh),
                mode: mode
            )
        }

        guard let redactedCG else {
            return
        }

        let targetRect = clamped.cgRect
        let corner = min(style.cornerRadius, min(targetRect.width, targetRect.height) * 0.25)

        context.saveGState()
        if corner > 0 {
            context.addPath(roundedRectPath(in: targetRect, radius: corner))
            context.clip()
        } else {
            context.clip(to: targetRect)
        }
        drawImageUpright(redactedCG, in: targetRect, into: context)
        context.restoreGState()
    }

    private static func cpuRedact(
        patchImage: CGImage,
        cropInPatch: CGRect,
        mode: RedactMode
    ) -> CGImage? {
        let width = patchImage.width
        let height = patchImage.height
        guard width > 0, height > 0 else { return nil }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        let rendered: Bool = pixels.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let ctx = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.setBlendMode(.copy)
            ctx.draw(patchImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }

        switch mode {
        case let .pixelate(scale):
            let block = max(2, Int(scale.rounded()))
            for by in stride(from: 0, to: height, by: block) {
                let yEnd = min(height, by + block)
                for bx in stride(from: 0, to: width, by: block) {
                    let xEnd = min(width, bx + block)
                    var sumR = 0
                    var sumG = 0
                    var sumB = 0
                    var sumA = 0
                    var count = 0
                    for y in by..<yEnd {
                        let rowOffset = y * width * 4
                        for x in bx..<xEnd {
                            let idx = rowOffset + x * 4
                            sumR += Int(pixels[idx])
                            sumG += Int(pixels[idx + 1])
                            sumB += Int(pixels[idx + 2])
                            sumA += Int(pixels[idx + 3])
                            count += 1
                        }
                    }
                    guard count > 0 else { continue }
                    let avgR = UInt8(sumR / count)
                    let avgG = UInt8(sumG / count)
                    let avgB = UInt8(sumB / count)
                    let avgA = UInt8(sumA / count)
                    for y in by..<yEnd {
                        let rowOffset = y * width * 4
                        for x in bx..<xEnd {
                            let idx = rowOffset + x * 4
                            pixels[idx] = avgR
                            pixels[idx + 1] = avgG
                            pixels[idx + 2] = avgB
                            pixels[idx + 3] = avgA
                        }
                    }
                }
            }

        case let .blur(radius):
            let boxRadius = max(1, Int(radius.rounded()))
            var temp = [UInt8](repeating: 0, count: pixels.count)
            let gaussianApproximationPasses = 3
            for _ in 0..<gaussianApproximationPasses {
                separableBoxBlurHorizontal(src: pixels, dst: &temp, width: width, height: height, radius: boxRadius)
                separableBoxBlurVertical(src: temp, dst: &pixels, width: width, height: height, radius: boxRadius)
            }
        }

        let filteredPatch: CGImage? = pixels.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let ctx = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }
            return ctx.makeImage()
        }

        return filteredPatch?.cropping(to: cropInPatch)
    }

    private static func separableBoxBlurHorizontal(
        src: [UInt8],
        dst: inout [UInt8],
        width: Int,
        height: Int,
        radius: Int
    ) {
        let kernelSize = radius * 2 + 1
        for y in 0..<height {
            let rowStart = y * width * 4
            var sumR = 0
            var sumG = 0
            var sumB = 0
            var sumA = 0
            for k in -radius...radius {
                let cx = min(max(k, 0), width - 1)
                let idx = rowStart + cx * 4
                sumR += Int(src[idx])
                sumG += Int(src[idx + 1])
                sumB += Int(src[idx + 2])
                sumA += Int(src[idx + 3])
            }
            for x in 0..<width {
                let outIdx = rowStart + x * 4
                dst[outIdx] = UInt8(sumR / kernelSize)
                dst[outIdx + 1] = UInt8(sumG / kernelSize)
                dst[outIdx + 2] = UInt8(sumB / kernelSize)
                dst[outIdx + 3] = UInt8(sumA / kernelSize)

                let removeX = min(max(x - radius, 0), width - 1)
                let addX = min(max(x + radius + 1, 0), width - 1)
                let remIdx = rowStart + removeX * 4
                let addIdx = rowStart + addX * 4
                sumR += Int(src[addIdx]) - Int(src[remIdx])
                sumG += Int(src[addIdx + 1]) - Int(src[remIdx + 1])
                sumB += Int(src[addIdx + 2]) - Int(src[remIdx + 2])
                sumA += Int(src[addIdx + 3]) - Int(src[remIdx + 3])
            }
        }
    }

    private static func separableBoxBlurVertical(
        src: [UInt8],
        dst: inout [UInt8],
        width: Int,
        height: Int,
        radius: Int
    ) {
        let kernelSize = radius * 2 + 1
        for x in 0..<width {
            var sumR = 0
            var sumG = 0
            var sumB = 0
            var sumA = 0
            for k in -radius...radius {
                let cy = min(max(k, 0), height - 1)
                let idx = (cy * width + x) * 4
                sumR += Int(src[idx])
                sumG += Int(src[idx + 1])
                sumB += Int(src[idx + 2])
                sumA += Int(src[idx + 3])
            }
            for y in 0..<height {
                let outIdx = (y * width + x) * 4
                dst[outIdx] = UInt8(sumR / kernelSize)
                dst[outIdx + 1] = UInt8(sumG / kernelSize)
                dst[outIdx + 2] = UInt8(sumB / kernelSize)
                dst[outIdx + 3] = UInt8(sumA / kernelSize)

                let removeY = min(max(y - radius, 0), height - 1)
                let addY = min(max(y + radius + 1, 0), height - 1)
                let remIdx = (removeY * width + x) * 4
                let addIdx = (addY * width + x) * 4
                sumR += Int(src[addIdx]) - Int(src[remIdx])
                sumG += Int(src[addIdx + 1]) - Int(src[remIdx + 1])
                sumB += Int(src[addIdx + 2]) - Int(src[remIdx + 2])
                sumA += Int(src[addIdx + 3]) - Int(src[remIdx + 3])
            }
        }
    }

    private static func drawHighlight(points: [ImagePoint], style: AnnotationStyle, into context: CGContext) {
        guard !points.isEmpty else { return }
        context.saveGState()
        context.setBlendMode(.multiply)
        context.setStrokeColor(style.strokeColor.withAlpha(style.opacity).cgColor)
        context.setLineWidth(style.strokeWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        addSmoothPath(points: points, to: context)
        context.strokePath()
        context.restoreGState()
    }

    private static func drawPen(points: [ImagePoint], style: AnnotationStyle, into context: CGContext) {
        guard !points.isEmpty else { return }
        context.saveGState()
        applyAnnotationShadowIfNeeded(style: style, into: context)
        context.setStrokeColor(style.strokeColor.withAlpha(style.opacity).cgColor)
        context.setLineWidth(style.strokeWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        addSmoothPath(points: points, to: context)
        context.strokePath()
        context.restoreGState()
    }

    private static func drawRectangle(rect: ImageRect, style: AnnotationStyle, into context: CGContext) {
        let cgRect = rect.normalized.cgRect
        guard cgRect.width > 0 || cgRect.height > 0 else { return }
        let radius = min(style.cornerRadius, min(cgRect.width, cgRect.height) * 0.5)
        let path = roundedRectPath(in: cgRect, radius: radius)

        context.saveGState()
        applyAnnotationShadowIfNeeded(style: style, into: context)
        if let fill = style.fillColor {
            context.addPath(path)
            context.setFillColor(fill.withAlpha(fill.alpha * style.opacity).cgColor)
            context.fillPath()
        }
        context.addPath(path)
        context.setStrokeColor(style.strokeColor.withAlpha(style.opacity).cgColor)
        context.setLineWidth(style.strokeWidth)
        context.setLineJoin(.round)
        context.strokePath()
        context.restoreGState()
    }

    private static func drawEllipse(rect: ImageRect, style: AnnotationStyle, into context: CGContext) {
        let cgRect = rect.normalized.cgRect
        guard cgRect.width > 0 || cgRect.height > 0 else { return }

        context.saveGState()
        applyAnnotationShadowIfNeeded(style: style, into: context)
        if let fill = style.fillColor {
            context.addEllipse(in: cgRect)
            context.setFillColor(fill.withAlpha(fill.alpha * style.opacity).cgColor)
            context.fillPath()
        }
        context.addEllipse(in: cgRect)
        context.setStrokeColor(style.strokeColor.withAlpha(style.opacity).cgColor)
        context.setLineWidth(style.strokeWidth)
        context.strokePath()
        context.restoreGState()
    }

    private static func drawArrow(
        start: ImagePoint,
        end: ImagePoint,
        curvature: CGFloat,
        style: AnnotationStyle,
        into context: CGContext
    ) {
        let chordLength = start.distance(to: end)
        guard chordLength >= 2 else { return }

        let control = Annotation.arrowControlPoint(start: start, end: end, curvature: curvature)
        let headLength = min(chordLength * 0.55, max(15, style.strokeWidth * 3.4))
        let headHalfWidth = max(9, style.strokeWidth * 2.1)
        let tailHalfWidth = max(1.2, style.strokeWidth * 0.28)
        let neckHalfWidth = max(2.8, style.strokeWidth * 0.65)

        var tx = end.x - control.x
        var ty = end.y - control.y
        let tLen = hypot(tx, ty)
        if tLen > 0.001 {
            tx /= tLen
            ty /= tLen
        } else {
            tx = (end.x - start.x) / chordLength
            ty = (end.y - start.y) / chordLength
        }
        let tipNormalX = -ty
        let tipNormalY = tx

        let approxCurveLength = chordLength + abs(curvature) * 0.6
        let neckT = max(0.05, min(0.92, 1.0 - (headLength * 0.72) / max(1, approxCurveLength)))

        let steps = 20
        var leftSide: [CGPoint] = []
        var rightSide: [CGPoint] = []
        leftSide.reserveCapacity(steps + 1)
        rightSide.reserveCapacity(steps + 1)

        for i in 0...steps {
            let frac = CGFloat(i) / CGFloat(steps)
            let t = frac * neckT
            let pt = Annotation.arrowQuadraticPoint(start: start, control: control, end: end, t: t)

            let ddx = 2 * (1 - t) * (control.x - start.x) + 2 * t * (end.x - control.x)
            let ddy = 2 * (1 - t) * (control.y - start.y) + 2 * t * (end.y - control.y)
            let dLen = hypot(ddx, ddy)
            let nx: CGFloat
            let ny: CGFloat
            if dLen > 0.001 {
                nx = -ddy / dLen
                ny = ddx / dLen
            } else {
                nx = tipNormalX
                ny = tipNormalY
            }

            let halfW = tailHalfWidth + (neckHalfWidth - tailHalfWidth) * frac
            leftSide.append(CGPoint(x: pt.x + nx * halfW, y: pt.y + ny * halfW))
            rightSide.append(CGPoint(x: pt.x - nx * halfW, y: pt.y - ny * halfW))
        }

        let headBase = ImagePoint(x: end.x - tx * headLength, y: end.y - ty * headLength)
        let leftWing = CGPoint(x: headBase.x + tipNormalX * headHalfWidth, y: headBase.y + tipNormalY * headHalfWidth)
        let rightWing = CGPoint(x: headBase.x - tipNormalX * headHalfWidth, y: headBase.y - tipNormalY * headHalfWidth)

        let path = CGMutablePath()
        if let firstLeft = leftSide.first {
            path.move(to: firstLeft)
            for pt in leftSide.dropFirst() {
                path.addLine(to: pt)
            }
            path.addLine(to: leftWing)
            path.addLine(to: end.cgPoint)
            path.addLine(to: rightWing)
            for pt in rightSide.reversed() {
                path.addLine(to: pt)
            }
            path.closeSubpath()
        }

        context.saveGState()
        applyAnnotationShadowIfNeeded(style: style, into: context)
        context.setFillColor(style.strokeColor.withAlpha(style.opacity).cgColor)
        context.addPath(path)
        context.fillPath()
        context.restoreGState()
    }

    private static func drawStepBadge(
        center: ImagePoint,
        number: Int,
        annotation: Annotation,
        into context: CGContext
    ) {
        let style = annotation.style
        let radius = annotation.stepBadgeRadius
        let circleRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        context.saveGState()
        applyAnnotationShadowIfNeeded(style: style, into: context)

        context.setFillColor(RGBAColor.pureWhite.withAlpha(style.opacity).cgColor)
        context.fillEllipse(in: circleRect)

        let ringWidth = max(2.2, radius * 0.125)
        let innerRect = circleRect.insetBy(dx: ringWidth, dy: ringWidth)
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.setFillColor(style.strokeColor.withAlpha(style.opacity).cgColor)
        context.fillEllipse(in: innerRect)

        context.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.12 * style.opacity))
        context.setLineWidth(1.0)
        context.strokeEllipse(in: innerRect.insetBy(dx: 0.5, dy: 0.5))

        let label = "\(number)"
        let fontSize = radius * 1.08
        let font = Annotation.makeUIFont(size: fontSize, weight: 0.40)
        let textColor = contrastingTextColor(for: style.strokeColor).withAlpha(style.opacity)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor.cgColor
        ]
        let attrString = NSAttributedString(string: label, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attrString)
        let glyphBounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)

        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: 1, y: -1)
        let drawX = -glyphBounds.width * 0.5 - glyphBounds.origin.x
        let drawY = -glyphBounds.height * 0.5 - glyphBounds.origin.y
        context.textPosition = CGPoint(x: drawX, y: drawY)
        CTLineDraw(line, context)
        context.restoreGState()

        context.restoreGState()
    }

    private static func drawText(
        origin: ImagePoint,
        text: String,
        maxWidth: CGFloat,
        backgroundPill: Bool,
        style: AnnotationStyle,
        into context: CGContext
    ) {
        let displayText = text.isEmpty ? "Text" : text
        let measured = Annotation.measureTextSize(
            text: displayText,
            fontSize: style.fontSize,
            maxWidth: maxWidth,
            backgroundPill: backgroundPill
        )
        let box = CGRect(origin: origin.cgPoint, size: measured.cgSize)

        context.saveGState()
        applyAnnotationShadowIfNeeded(style: style, into: context)

        let textRect: CGRect
        let foregroundColor: RGBAColor

        if backgroundPill {
            let pillRadius = min(style.cornerRadius > 0 ? style.cornerRadius : 10, box.height * 0.45)
            let pillColor = (style.fillColor ?? style.strokeColor).withAlpha(0.95 * style.opacity)
            context.addPath(roundedRectPath(in: box, radius: pillRadius))
            context.setFillColor(pillColor.cgColor)
            context.fillPath()
            context.setShadow(offset: .zero, blur: 0, color: nil)

            let pad = Annotation.textPillPadding(fontSize: style.fontSize)
            textRect = box.insetBy(dx: pad.horizontal, dy: pad.vertical)
            foregroundColor = contrastingTextColor(for: pillColor).withAlpha(style.opacity)

            let luminance = 0.2126 * pillColor.red + 0.7152 * pillColor.green + 0.0722 * pillColor.blue
            let rimColor = luminance > 0.68
                ? RGBAColor.inkBlack.withAlpha(0.10 * style.opacity).cgColor
                : RGBAColor.pureWhite.withAlpha(0.20 * style.opacity).cgColor
            context.addPath(roundedRectPath(in: box.insetBy(dx: 0.5, dy: 0.5), radius: max(0, pillRadius - 0.5)))
            context.setStrokeColor(rimColor)
            context.setLineWidth(1.0)
            context.strokePath()
        } else {
            textRect = box
            foregroundColor = style.strokeColor.withAlpha(style.opacity)
        }

        let font = Annotation.makeUIFont(size: style.fontSize, weight: 0.23)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): foregroundColor.cgColor
        ]
        let attrString = NSAttributedString(string: displayText, attributes: attributes)
        let framesetter = CTFramesetterCreateWithAttributedString(attrString)

        // Flip locally so CoreText renders upright in our top-left flipped context.
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: textRect.minX, y: textRect.maxY)
        context.scaleBy(x: 1, y: -1)
        let localPath = CGPath(rect: CGRect(origin: .zero, size: textRect.size), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), localPath, nil)
        CTFrameDraw(frame, context)
        context.restoreGState()

        context.restoreGState()
    }

    private static func addSmoothPath(points: [ImagePoint], to context: CGContext) {
        guard let first = points.first else { return }
        if points.count == 1 {
            context.move(to: first.cgPoint)
            context.addLine(to: CGPoint(x: first.x + 0.1, y: first.y + 0.1))
            return
        }
        if points.count == 2 {
            context.move(to: first.cgPoint)
            context.addLine(to: points[1].cgPoint)
            return
        }

        context.move(to: first.cgPoint)
        for i in 1..<(points.count - 1) {
            let mid = points[i].midpoint(to: points[i + 1])
            context.addQuadCurve(to: mid.cgPoint, control: points[i].cgPoint)
        }
        if let last = points.last {
            context.addLine(to: last.cgPoint)
        }
    }

    private static func applyAnnotationShadowIfNeeded(style: AnnotationStyle, into context: CGContext) {
        guard style.hasShadow else { return }
        context.setShadow(
            offset: CGSize(width: 0, height: -2.5),
            blur: 6,
            color: RGBAColor(red: 0, green: 0, blue: 0, alpha: 0.28 * style.opacity).cgColor
        )
    }

    private static func roundedRectPath(in rect: CGRect, radius: CGFloat) -> CGPath {
        let clampedRadius = max(0, min(radius, min(rect.width, rect.height) * 0.5))
        if clampedRadius <= 0 {
            return CGPath(rect: rect, transform: nil)
        }
        return CGPath(
            roundedRect: rect,
            cornerWidth: clampedRadius,
            cornerHeight: clampedRadius,
            transform: nil
        )
    }

    private static func contrastingTextColor(for background: RGBAColor) -> RGBAColor {
        let luminance = 0.2126 * background.red + 0.7152 * background.green + 0.0722 * background.blue
        return luminance > 0.68 ? .inkBlack : .pureWhite
    }
}
