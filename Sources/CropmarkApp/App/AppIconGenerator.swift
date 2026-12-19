import CoreGraphics
import CropmarkCore
import Foundation

public enum AppIconGenerator {
    private static let iconsetEntries: [(filename: String, pixels: Int, icnsType: String)] = [
        ("icon_16x16.png", 16, "icp4"),
        ("icon_16x16@2x.png", 32, "ic11"),
        ("icon_32x32.png", 32, "icp5"),
        ("icon_32x32@2x.png", 64, "ic12"),
        ("icon_128x128.png", 128, "ic07"),
        ("icon_128x128@2x.png", 256, "ic13"),
        ("icon_256x256.png", 256, "ic08"),
        ("icon_256x256@2x.png", 512, "ic14"),
        ("icon_512x512.png", 512, "ic09"),
        ("icon_512x512@2x.png", 1024, "ic10")
    ]

    public static func renderIcon(size: Int) -> CGImage? {
        let px = max(16, size)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: nil,
            width: px,
            height: px,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        let s = CGFloat(px)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high
        ctx.clear(CGRect(x: 0, y: 0, width: s, height: s))

        // Top-left coordinate system (+y downward)
        ctx.translateBy(x: 0, y: s)
        ctx.scaleBy(x: 1, y: -1)

        // Standard macOS Big Sur+ Dock icon margin (~10% inset)
        let margin = s * 0.098
        let tileRect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
        let cornerRadius = tileRect.width * 0.2237
        let squirclePath = continuousRoundedRect(in: tileRect, radius: cornerRadius)

        // 1. Soft Dock drop shadow
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.022),
            blur: s * 0.042,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.36)
        )
        ctx.addPath(squirclePath)
        ctx.setFillColor(CGColor(red: 0.09, green: 0.10, blue: 0.16, alpha: 1.0))
        ctx.fillPath()
        ctx.restoreGState()

        // 2. Deep graphite-to-midnight-indigo studio backdrop inside squircle
        ctx.saveGState()
        ctx.addPath(squirclePath)
        ctx.clip()

        let baseColors = [
            CGColor(red: 0.176, green: 0.188, blue: 0.259, alpha: 1.0),
            CGColor(red: 0.106, green: 0.114, blue: 0.184, alpha: 1.0),
            CGColor(red: 0.059, green: 0.067, blue: 0.125, alpha: 1.0)
        ] as CFArray
        if let baseGrad = CGGradient(colorsSpace: colorSpace, colors: baseColors, locations: [0.0, 0.55, 1.0]) {
            ctx.drawLinearGradient(
                baseGrad,
                start: CGPoint(x: tileRect.minX, y: tileRect.minY),
                end: CGPoint(x: tileRect.maxX, y: tileRect.maxY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Ambient indigo & warm coral studio glows
        let indigoGlowColors = [
            CGColor(red: 0.31, green: 0.42, blue: 0.96, alpha: 0.34),
            CGColor(red: 0.31, green: 0.42, blue: 0.96, alpha: 0.0)
        ] as CFArray
        if let indigoGlow = CGGradient(colorsSpace: colorSpace, colors: indigoGlowColors, locations: [0, 1]) {
            ctx.drawRadialGradient(
                indigoGlow,
                startCenter: CGPoint(x: tileRect.minX + tileRect.width * 0.22, y: tileRect.minY + tileRect.height * 0.18),
                startRadius: 0,
                endCenter: CGPoint(x: tileRect.minX + tileRect.width * 0.22, y: tileRect.minY + tileRect.height * 0.18),
                endRadius: tileRect.width * 0.72,
                options: [.drawsAfterEndLocation]
            )
        }

        let coralGlowColors = [
            CGColor(red: 1.0, green: 0.31, blue: 0.26, alpha: 0.22),
            CGColor(red: 1.0, green: 0.31, blue: 0.26, alpha: 0.0)
        ] as CFArray
        if let coralGlow = CGGradient(colorsSpace: colorSpace, colors: coralGlowColors, locations: [0, 1]) {
            ctx.drawRadialGradient(
                coralGlow,
                startCenter: CGPoint(x: tileRect.maxX - tileRect.width * 0.2, y: tileRect.maxY - tileRect.height * 0.2),
                startRadius: 0,
                endCenter: CGPoint(x: tileRect.maxX - tileRect.width * 0.2, y: tileRect.maxY - tileRect.height * 0.2),
                endRadius: tileRect.width * 0.58,
                options: [.drawsAfterEndLocation]
            )
        }

        // Top specular studio sheen
        let sheenRect = CGRect(
            x: tileRect.minX - tileRect.width * 0.1,
            y: tileRect.minY - tileRect.height * 0.28,
            width: tileRect.width * 1.2,
            height: tileRect.height * 0.65
        )
        let sheenColors = [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.16),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
        ] as CFArray
        if let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0, 1]) {
            ctx.saveGState()
            ctx.addEllipse(in: sheenRect)
            ctx.clip()
            ctx.drawLinearGradient(
                sheenGrad,
                start: CGPoint(x: tileRect.midX, y: tileRect.minY),
                end: CGPoint(x: tileRect.midX, y: tileRect.minY + tileRect.height * 0.42),
                options: []
            )
            ctx.restoreGState()
        }

        // 3. Frosted translucent inner viewfinder card
        let cardInset = tileRect.width * 0.215
        let cardRect = tileRect.insetBy(dx: cardInset, dy: cardInset)
        let cardRadius = cardRect.width * 0.18
        let cardPath = continuousRoundedRect(in: cardRect, radius: cardRadius)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.014),
            blur: s * 0.032,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42)
        )
        ctx.addPath(cardPath)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.11))
        ctx.fillPath()
        ctx.restoreGState()

        // Inner frosted gradient & subtle rule-of-thirds lines
        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()
        let glassColors = [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.20),
            CGColor(red: 0.72, green: 0.80, blue: 1.0, alpha: 0.07)
        ] as CFArray
        if let glassGrad = CGGradient(colorsSpace: colorSpace, colors: glassColors, locations: [0, 1]) {
            ctx.drawLinearGradient(
                glassGrad,
                start: CGPoint(x: cardRect.minX, y: cardRect.minY),
                end: CGPoint(x: cardRect.maxX, y: cardRect.maxY),
                options: []
            )
        }

        if px >= 64 {
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.09))
            ctx.setLineWidth(max(1, s * 0.004))
            for i in 1...2 {
                let frac = CGFloat(i) / 3.0
                let x = cardRect.minX + cardRect.width * frac
                let y = cardRect.minY + cardRect.height * frac
                ctx.move(to: CGPoint(x: x, y: cardRect.minY))
                ctx.addLine(to: CGPoint(x: x, y: cardRect.maxY))
                ctx.move(to: CGPoint(x: cardRect.minX, y: y))
                ctx.addLine(to: CGPoint(x: cardRect.maxX, y: y))
            }
            ctx.strokePath()
        }
        ctx.restoreGState()

        // Card crisp glass edge
        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
        ctx.setLineWidth(max(1.0, s * 0.008))
        ctx.strokePath()
        ctx.restoreGState()

        // 4. Crisp white geometric corner crop marks
        let frameInset = tileRect.width * 0.145
        let markRect = tileRect.insetBy(dx: frameInset, dy: frameInset)
        let arm = markRect.width * 0.23
        let strokeW = max(1.6, tileRect.width * 0.052)

        let marksPath = CGMutablePath()
        // Top-left
        marksPath.move(to: CGPoint(x: markRect.minX, y: markRect.minY + arm))
        marksPath.addLine(to: CGPoint(x: markRect.minX, y: markRect.minY))
        marksPath.addLine(to: CGPoint(x: markRect.minX + arm, y: markRect.minY))
        // Top-right
        marksPath.move(to: CGPoint(x: markRect.maxX - arm, y: markRect.minY))
        marksPath.addLine(to: CGPoint(x: markRect.maxX, y: markRect.minY))
        marksPath.addLine(to: CGPoint(x: markRect.maxX, y: markRect.minY + arm))
        // Bottom-right
        marksPath.move(to: CGPoint(x: markRect.maxX, y: markRect.maxY - arm))
        marksPath.addLine(to: CGPoint(x: markRect.maxX, y: markRect.maxY))
        marksPath.addLine(to: CGPoint(x: markRect.maxX - arm, y: markRect.maxY))
        // Bottom-left
        marksPath.move(to: CGPoint(x: markRect.minX + arm, y: markRect.maxY))
        marksPath.addLine(to: CGPoint(x: markRect.minX, y: markRect.maxY))
        marksPath.addLine(to: CGPoint(x: markRect.minX, y: markRect.maxY - arm))

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.008),
            blur: s * 0.018,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45)
        )
        ctx.addPath(marksPath)
        ctx.setStrokeColor(CGColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 0.98))
        ctx.setLineWidth(strokeW)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()

        // 5. Vibrant coral-red tapered accent arrow + precision shutter dot inside the viewfinder
        let arrowStart = CGPoint(
            x: cardRect.minX + cardRect.width * 0.24,
            y: cardRect.maxY - cardRect.height * 0.24
        )
        let arrowEnd = CGPoint(
            x: cardRect.maxX - cardRect.width * 0.21,
            y: cardRect.minY + cardRect.height * 0.21
        )
        drawTaperedAccentArrow(
            from: arrowStart,
            to: arrowEnd,
            scale: tileRect.width,
            colorSpace: colorSpace,
            into: ctx
        )

        // Subtle shutter accent dot in top-left of card
        let dotRadius = max(1.2, tileRect.width * 0.036)
        let dotCenter = CGPoint(
            x: cardRect.minX + cardRect.width * 0.24,
            y: cardRect.minY + cardRect.height * 0.24
        )
        let dotRect = CGRect(
            x: dotCenter.x - dotRadius,
            y: dotCenter.y - dotRadius,
            width: dotRadius * 2,
            height: dotRadius * 2
        )
        ctx.saveGState()
        ctx.setFillColor(RGBAColor.pureWhite.withAlpha(0.92).cgColor)
        ctx.fillEllipse(in: dotRect)
        ctx.restoreGState()

        ctx.restoreGState() // end squircle clip

        // 6. Crisp subtle inner highlight rim around squircle
        ctx.saveGState()
        let rimWidth = max(1.0, s * 0.007)
        let rimRect = tileRect.insetBy(dx: rimWidth * 0.5, dy: rimWidth * 0.5)
        let rimPath = continuousRoundedRect(in: rimRect, radius: max(1, cornerRadius - rimWidth * 0.5))
        ctx.addPath(rimPath)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
        ctx.setLineWidth(rimWidth)
        ctx.strokePath()
        ctx.restoreGState()

        return ctx.makeImage()
    }

    public static func writeIconset(to iconsetURL: URL) throws {
        try FileManager.default.createDirectory(
            at: iconsetURL,
            withIntermediateDirectories: true,
            attributes: nil
        )

        for entry in iconsetEntries {
            guard let image = renderIcon(size: entry.pixels) else {
                throw NSError(
                    domain: "CropmarkApp.AppIconGenerator",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Failed to render icon at \(entry.pixels)px"]
                )
            }
            let dpi: Double = entry.filename.contains("@2x") ? 144.0 : 72.0
            guard let data = ImageExporter.encode(image: image, format: .png, dpi: dpi) else {
                throw NSError(
                    domain: "CropmarkApp.AppIconGenerator",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Failed to encode \(entry.filename)"]
                )
            }
            let dest = iconsetURL.appendingPathComponent(entry.filename)
            try data.write(to: dest, options: .atomic)
        }
    }

    /// Writes a standard Apple `.icns` container directly containing all 10 PNG resolutions.
    /// Useful both standalone and as a deterministic fallback when `iconutil` is unavailable in headless/sandboxed builds.
    public static func writeICNS(to icnsURL: URL) throws {
        var body = Data()
        for entry in iconsetEntries {
            guard let image = renderIcon(size: entry.pixels) else {
                throw NSError(
                    domain: "CropmarkApp.AppIconGenerator",
                    code: 3,
                    userInfo: [NSLocalizedDescriptionKey: "Failed to render icon at \(entry.pixels)px"]
                )
            }
            let dpi: Double = entry.filename.contains("@2x") ? 144.0 : 72.0
            guard let pngData = ImageExporter.encode(image: image, format: .png, dpi: dpi) else {
                throw NSError(
                    domain: "CropmarkApp.AppIconGenerator",
                    code: 4,
                    userInfo: [NSLocalizedDescriptionKey: "Failed to encode \(entry.filename)"]
                )
            }
            let chunkLength = UInt32(8 + pngData.count).bigEndian
            body.append(contentsOf: entry.icnsType.utf8)
            withUnsafeBytes(of: chunkLength) { body.append(contentsOf: $0) }
            body.append(pngData)
        }

        var icnsData = Data()
        let totalLength = UInt32(8 + body.count).bigEndian
        icnsData.append(contentsOf: "icns".utf8)
        withUnsafeBytes(of: totalLength) { icnsData.append(contentsOf: $0) }
        icnsData.append(body)

        try FileManager.default.createDirectory(
            at: icnsURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: nil
        )
        try icnsData.write(to: icnsURL, options: .atomic)
    }

    private static func drawTaperedAccentArrow(
        from start: CGPoint,
        to end: CGPoint,
        scale: CGFloat,
        colorSpace: CGColorSpace,
        into ctx: CGContext
    ) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else { return }

        let ux = dx / length
        let uy = dy / length
        let nx = -uy
        let ny = ux

        let tailHalf = max(1.2, scale * 0.017)
        let neckHalf = max(2.2, scale * 0.036)
        let headLength = min(length * 0.52, scale * 0.145)
        let headHalf = max(4.0, scale * 0.105)
        let neckDist = max(0, length - headLength * 0.72)

        let neckPoint = CGPoint(x: start.x + ux * neckDist, y: start.y + uy * neckDist)
        let headBase = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: start.x + nx * tailHalf, y: start.y + ny * tailHalf))
        path.addLine(to: CGPoint(x: neckPoint.x + nx * neckHalf, y: neckPoint.y + ny * neckHalf))
        path.addLine(to: CGPoint(x: headBase.x + nx * headHalf, y: headBase.y + ny * headHalf))
        path.addLine(to: end)
        path.addLine(to: CGPoint(x: headBase.x - nx * headHalf, y: headBase.y - ny * headHalf))
        path.addLine(to: CGPoint(x: neckPoint.x - nx * neckHalf, y: neckPoint.y - ny * neckHalf))
        path.addLine(to: CGPoint(x: start.x - nx * tailHalf, y: start.y - ny * tailHalf))
        path.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -scale * 0.014),
            blur: scale * 0.035,
            color: CGColor(red: 1.0, green: 0.25, blue: 0.22, alpha: 0.45)
        )
        ctx.addPath(path)
        ctx.setFillColor(RGBAColor.coralRed.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Luminous coral-to-orange gradient overlay inside arrow
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let arrowColors = [
            CGColor(red: 1.0, green: 0.46, blue: 0.26, alpha: 1.0),
            CGColor(red: 1.0, green: 0.23, blue: 0.29, alpha: 1.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: arrowColors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        ctx.restoreGState()
    }

    private static func continuousRoundedRect(in rect: CGRect, radius: CGFloat) -> CGPath {
        let r = min(radius, min(rect.width, rect.height) * 0.5)
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }
}
