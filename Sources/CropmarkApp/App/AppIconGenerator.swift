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

        ctx.translateBy(x: 0, y: s)
        ctx.scaleBy(x: 1, y: -1)

        let margin = s * 0.098
        let tileRect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
        let cornerRadius = tileRect.width * 0.2237
        let squirclePath = continuousRoundedRect(in: tileRect, radius: cornerRadius)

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

        ctx.saveGState()
        ctx.addPath(squirclePath)
        ctx.clip()

        let baseColors = [
            CGColor(red: 0.165, green: 0.173, blue: 0.204, alpha: 1.0),
            CGColor(red: 0.098, green: 0.104, blue: 0.129, alpha: 1.0),
            CGColor(red: 0.063, green: 0.067, blue: 0.086, alpha: 1.0)
        ] as CFArray
        if let baseGrad = CGGradient(colorsSpace: colorSpace, colors: baseColors, locations: [0.0, 0.48, 1.0]) {
            ctx.drawLinearGradient(
                baseGrad,
                start: CGPoint(x: tileRect.midX, y: tileRect.minY),
                end: CGPoint(x: tileRect.midX, y: tileRect.maxY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        let topLightColors = [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.08),
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
        ] as CFArray
        if let topLight = CGGradient(colorsSpace: colorSpace, colors: topLightColors, locations: [0, 1]) {
            ctx.drawRadialGradient(
                topLight,
                startCenter: CGPoint(x: tileRect.midX, y: tileRect.minY + tileRect.height * 0.08),
                startRadius: 0,
                endCenter: CGPoint(x: tileRect.midX, y: tileRect.minY + tileRect.height * 0.08),
                endRadius: tileRect.width * 0.68,
                options: [.drawsAfterEndLocation]
            )
        }

        let vermilionGlowColors = [
            CGColor(red: 0.965, green: 0.302, blue: 0.247, alpha: 0.22),
            CGColor(red: 0.965, green: 0.302, blue: 0.247, alpha: 0.0)
        ] as CFArray
        if let vermilionGlow = CGGradient(colorsSpace: colorSpace, colors: vermilionGlowColors, locations: [0, 1]) {
            ctx.drawRadialGradient(
                vermilionGlow,
                startCenter: CGPoint(x: tileRect.maxX - tileRect.width * 0.16, y: tileRect.maxY - tileRect.height * 0.16),
                startRadius: 0,
                endCenter: CGPoint(x: tileRect.maxX - tileRect.width * 0.16, y: tileRect.maxY - tileRect.height * 0.16),
                endRadius: tileRect.width * 0.56,
                options: [.drawsAfterEndLocation]
            )
        }

        let cardInset = tileRect.width * 0.225
        let cardRect = tileRect.insetBy(dx: cardInset, dy: cardInset)
        let cardRadius = cardRect.width * 0.16
        let cardPath = continuousRoundedRect(in: cardRect, radius: cardRadius)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.016),
            blur: s * 0.036,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.44)
        )
        ctx.addPath(cardPath)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.07))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()
        let glassColors = [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.12),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.03)
        ] as CFArray
        if let glassGrad = CGGradient(colorsSpace: colorSpace, colors: glassColors, locations: [0, 1]) {
            ctx.drawLinearGradient(
                glassGrad,
                start: CGPoint(x: cardRect.midX, y: cardRect.minY),
                end: CGPoint(x: cardRect.midX, y: cardRect.maxY),
                options: []
            )
        }
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.20))
        ctx.setLineWidth(max(1.0, s * 0.0045))
        ctx.strokePath()
        ctx.restoreGState()

        let frameInset = tileRect.width * 0.145
        let markRect = tileRect.insetBy(dx: frameInset, dy: frameInset)
        let arm = markRect.width * 0.22
        let strokeW = max(1.6, tileRect.width * 0.038)

        let marksPath = CGMutablePath()
        marksPath.move(to: CGPoint(x: markRect.minX, y: markRect.minY + arm))
        marksPath.addLine(to: CGPoint(x: markRect.minX, y: markRect.minY))
        marksPath.addLine(to: CGPoint(x: markRect.minX + arm, y: markRect.minY))
        marksPath.move(to: CGPoint(x: markRect.maxX - arm, y: markRect.minY))
        marksPath.addLine(to: CGPoint(x: markRect.maxX, y: markRect.minY))
        marksPath.addLine(to: CGPoint(x: markRect.maxX, y: markRect.minY + arm))
        marksPath.move(to: CGPoint(x: markRect.maxX, y: markRect.maxY - arm))
        marksPath.addLine(to: CGPoint(x: markRect.maxX, y: markRect.maxY))
        marksPath.addLine(to: CGPoint(x: markRect.maxX - arm, y: markRect.maxY))
        marksPath.move(to: CGPoint(x: markRect.minX + arm, y: markRect.maxY))
        marksPath.addLine(to: CGPoint(x: markRect.minX, y: markRect.maxY))
        marksPath.addLine(to: CGPoint(x: markRect.minX, y: markRect.maxY - arm))

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.008),
            blur: s * 0.02,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42)
        )
        ctx.addPath(marksPath)
        ctx.setStrokeColor(CGColor(red: 0.97, green: 0.975, blue: 0.985, alpha: 0.96))
        ctx.setLineWidth(strokeW)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()

        let arrowStart = CGPoint(
            x: cardRect.minX + cardRect.width * 0.22,
            y: cardRect.maxY - cardRect.height * 0.22
        )
        let arrowEnd = CGPoint(
            x: cardRect.maxX - cardRect.width * 0.19,
            y: cardRect.minY + cardRect.height * 0.19
        )
        drawTaperedAccentArrow(
            from: arrowStart,
            to: arrowEnd,
            scale: tileRect.width,
            colorSpace: colorSpace,
            into: ctx
        )

        ctx.restoreGState()

        ctx.saveGState()
        let rimWidth = max(1.0, s * 0.004)
        let rimRect = tileRect.insetBy(dx: rimWidth * 0.5, dy: rimWidth * 0.5)
        let rimPath = continuousRoundedRect(in: rimRect, radius: max(1, cornerRadius - rimWidth * 0.5))
        ctx.addPath(rimPath)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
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
            offset: CGSize(width: 0, height: -scale * 0.016),
            blur: scale * 0.038,
            color: CGColor(red: 0.965, green: 0.26, blue: 0.22, alpha: 0.42)
        )
        ctx.addPath(path)
        ctx.setFillColor(RGBAColor.coralRed.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let arrowColors = [
            CGColor(red: 0.985, green: 0.424, blue: 0.278, alpha: 1.0),
            CGColor(red: 0.945, green: 0.247, blue: 0.235, alpha: 1.0)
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
