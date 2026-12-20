import CoreGraphics
import CoreText
import Foundation

public struct RGBAColor: Sendable, Equatable, Hashable, Codable {
    public var red: CGFloat
    public var green: CGFloat
    public var blue: CGFloat
    public var alpha: CGFloat

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1.0) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
        self.alpha = min(max(alpha, 0), 1)
    }

    public init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }

        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value) else {
            return nil
        }

        switch cleaned.count {
        case 3:
            let r = CGFloat((value >> 8) & 0xF) / 15.0
            let g = CGFloat((value >> 4) & 0xF) / 15.0
            let b = CGFloat(value & 0xF) / 15.0
            self.init(red: r, green: g, blue: b, alpha: 1.0)
        case 6:
            let r = CGFloat((value >> 16) & 0xFF) / 255.0
            let g = CGFloat((value >> 8) & 0xFF) / 255.0
            let b = CGFloat(value & 0xFF) / 255.0
            self.init(red: r, green: g, blue: b, alpha: 1.0)
        case 8:
            let r = CGFloat((value >> 24) & 0xFF) / 255.0
            let g = CGFloat((value >> 16) & 0xFF) / 255.0
            let b = CGFloat((value >> 8) & 0xFF) / 255.0
            let a = CGFloat(value & 0xFF) / 255.0
            self.init(red: r, green: g, blue: b, alpha: a)
        default:
            return nil
        }
    }

    public var hexString: String {
        let r = Int((red * 255.0).rounded())
        let g = Int((green * 255.0).rounded())
        let b = Int((blue * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    public var cgColor: CGColor {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGColor(colorSpace: colorSpace, components: [red, green, blue, alpha])
            ?? CGColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    public func withAlpha(_ newAlpha: CGFloat) -> RGBAColor {
        RGBAColor(red: red, green: green, blue: blue, alpha: newAlpha)
    }

    public static let coralRed = RGBAColor(red: 0.965, green: 0.302, blue: 0.247)
    public static let amberOrange = RGBAColor(red: 0.961, green: 0.608, blue: 0.137)
    public static let sunnyYellow = RGBAColor(red: 0.980, green: 0.808, blue: 0.165)
    public static let emeraldGreen = RGBAColor(red: 0.184, green: 0.788, blue: 0.416)
    public static let skyBlue = RGBAColor(red: 0.157, green: 0.533, blue: 0.969)
    public static let royalViolet = RGBAColor(red: 0.647, green: 0.392, blue: 0.933)
    public static let inkBlack = RGBAColor(red: 0.098, green: 0.102, blue: 0.118)
    public static let pureWhite = RGBAColor(red: 1.0, green: 1.0, blue: 1.0)
    public static let clear = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0)

    public static let palette: [RGBAColor] = [
        .coralRed,
        .amberOrange,
        .sunnyYellow,
        .emeraldGreen,
        .skyBlue,
        .royalViolet,
        .inkBlack,
        .pureWhite
    ]
}

public struct AnnotationStyle: Sendable, Equatable, Hashable, Codable {
    public var strokeColor: RGBAColor
    public var fillColor: RGBAColor?
    public var strokeWidth: CGFloat
    public var fontSize: CGFloat
    public var cornerRadius: CGFloat
    public var hasShadow: Bool
    public var opacity: CGFloat

    public static let `default` = AnnotationStyle(
        strokeColor: .coralRed,
        fillColor: nil,
        strokeWidth: 4,
        fontSize: 24,
        cornerRadius: 8,
        hasShadow: true,
        opacity: 1.0
    )

    public init(
        strokeColor: RGBAColor = .coralRed,
        fillColor: RGBAColor? = nil,
        strokeWidth: CGFloat = 4,
        fontSize: CGFloat = 24,
        cornerRadius: CGFloat = 8,
        hasShadow: Bool = true,
        opacity: CGFloat = 1.0
    ) {
        self.strokeColor = strokeColor
        self.fillColor = fillColor
        self.strokeWidth = max(1, strokeWidth)
        self.fontSize = max(8, fontSize)
        self.cornerRadius = max(0, cornerRadius)
        self.hasShadow = hasShadow
        self.opacity = min(max(opacity, 0), 1)
    }
}

public enum RedactMode: Sendable, Equatable, Hashable, Codable {
    case pixelate(scale: CGFloat)
    case blur(radius: CGFloat)

    public static let defaultPixelate: RedactMode = .pixelate(scale: 16)
    public static let defaultBlur: RedactMode = .blur(radius: 14)
}

public enum ArrowEndpoint: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case start
    case end
    case control
}

public enum AnnotationKind: Sendable, Equatable, Hashable, Codable {
    case arrow(start: ImagePoint, end: ImagePoint, curvature: CGFloat)
    case rectangle(rect: ImageRect)
    case ellipse(rect: ImageRect)
    case highlight(points: [ImagePoint])
    case pen(points: [ImagePoint])
    case text(origin: ImagePoint, text: String, maxWidth: CGFloat, backgroundPill: Bool)
    case stepBadge(center: ImagePoint, number: Int)
    case redact(rect: ImageRect, mode: RedactMode)
}

public struct Annotation: Sendable, Equatable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var kind: AnnotationKind
    public var style: AnnotationStyle

    public init(id: UUID = UUID(), kind: AnnotationKind, style: AnnotationStyle = .default) {
        self.id = id
        self.kind = kind
        self.style = style
    }

    public var stepBadgeRadius: CGFloat {
        max(16, style.fontSize * 0.85)
    }

    public var resizeHandles: [ResizeHandle] {
        switch kind {
        case .rectangle, .ellipse, .redact:
            ResizeHandle.allCases
        case .arrow, .highlight, .pen, .text, .stepBadge:
            []
        }
    }

    public static func arrowControlPoint(
        start: ImagePoint,
        end: ImagePoint,
        curvature: CGFloat
    ) -> ImagePoint {
        let mid = start.midpoint(to: end)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0.001 else {
            return mid
        }
        let nx = -dy / length
        let ny = dx / length
        return ImagePoint(x: mid.x + nx * curvature, y: mid.y + ny * curvature)
    }

    public static func arrowCurvature(
        start: ImagePoint,
        end: ImagePoint,
        controlPoint: ImagePoint
    ) -> CGFloat {
        let mid = start.midpoint(to: end)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0.001 else {
            return 0
        }
        let nx = -dy / length
        let ny = dx / length
        let vx = controlPoint.x - mid.x
        let vy = controlPoint.y - mid.y
        return vx * nx + vy * ny
    }

    public static func arrowQuadraticPoint(
        start: ImagePoint,
        control: ImagePoint,
        end: ImagePoint,
        t: CGFloat
    ) -> ImagePoint {
        let omt = 1 - t
        let x = omt * omt * start.x + 2 * omt * t * control.x + t * t * end.x
        let y = omt * omt * start.y + 2 * omt * t * control.y + t * t * end.y
        return ImagePoint(x: x, y: y)
    }

    public static func makeUIFont(size: CGFloat, weight: CGFloat = 0.0) -> CTFont {
        let clampedSize = max(8, size)
        let baseFont = CTFontCreateUIFontForLanguage(.system, clampedSize, nil)
            ?? CTFontCreateWithName("HelveticaNeue" as CFString, clampedSize, nil)
        guard abs(weight) > 0.001 else {
            return baseFont
        }
        let baseDescriptor = CTFontCopyFontDescriptor(baseFont)
        let traits: [CFString: Any] = [kCTFontWeightTrait: weight]
        let attributes: [CFString: Any] = [kCTFontTraitsAttribute: traits]
        let weightedDescriptor = CTFontDescriptorCreateCopyWithAttributes(baseDescriptor, attributes as CFDictionary)
        return CTFontCreateWithFontDescriptor(weightedDescriptor, clampedSize, nil)
    }

    public static func textPillPadding(fontSize: CGFloat) -> (horizontal: CGFloat, vertical: CGFloat) {
        (horizontal: max(12, fontSize * 0.6), vertical: max(7, fontSize * 0.34))
    }

    public static func measureTextSize(
        text: String,
        fontSize: CGFloat,
        maxWidth: CGFloat,
        backgroundPill: Bool
    ) -> ImageSize {
        let displayText = text.isEmpty ? "Text" : text
        let font = makeUIFont(size: max(8, fontSize), weight: 0.23)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]
        let attrString = NSAttributedString(string: displayText, attributes: attributes)
        let framesetter = CTFramesetterCreateWithAttributedString(attrString)
        let constrainedWidth = max(40, maxWidth)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: 0),
            nil,
            CGSize(width: constrainedWidth, height: 10_000),
            nil
        )
        let baseWidth = ceil(max(suggested.width, fontSize * 1.2))
        let baseHeight = ceil(max(suggested.height, fontSize * 1.25))
        if backgroundPill {
            let pad = textPillPadding(fontSize: fontSize)
            return ImageSize(width: baseWidth + pad.horizontal * 2, height: baseHeight + pad.vertical * 2)
        }
        return ImageSize(width: baseWidth, height: baseHeight)
    }

    public func arrowEndpointPoint(for endpoint: ArrowEndpoint) -> ImagePoint? {
        guard case let .arrow(start, end, curvature) = kind else {
            return nil
        }
        switch endpoint {
        case .start:
            return start
        case .end:
            return end
        case .control:
            let ctrl = Self.arrowControlPoint(start: start, end: end, curvature: curvature)
            return Self.arrowQuadraticPoint(start: start, control: ctrl, end: end, t: 0.5)
        }
    }

    public var boundingRect: ImageRect {
        switch kind {
        case let .arrow(start, end, curvature):
            let ctrl = Self.arrowControlPoint(start: start, end: end, curvature: curvature)
            let midCurve = Self.arrowQuadraticPoint(start: start, control: ctrl, end: end, t: 0.5)
            let minX = min(start.x, end.x, midCurve.x)
            let maxX = max(start.x, end.x, midCurve.x)
            let minY = min(start.y, end.y, midCurve.y)
            let maxY = max(start.y, end.y, midCurve.y)
            let pad = max(12, style.strokeWidth * 2.5)
            return ImageRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                .outsetBy(dx: pad, dy: pad)
        case let .rectangle(rect), let .ellipse(rect), let .redact(rect, _):
            return rect.normalized
        case let .highlight(points), let .pen(points):
            guard let first = points.first else {
                return .zero
            }
            var minX = first.x
            var maxX = first.x
            var minY = first.y
            var maxY = first.y
            for p in points.dropFirst() {
                minX = min(minX, p.x)
                maxX = max(maxX, p.x)
                minY = min(minY, p.y)
                maxY = max(maxY, p.y)
            }
            let half = style.strokeWidth * 0.5
            return ImageRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                .outsetBy(dx: half, dy: half)
        case let .text(origin, text, maxWidth, backgroundPill):
            let size = Self.measureTextSize(
                text: text,
                fontSize: style.fontSize,
                maxWidth: maxWidth,
                backgroundPill: backgroundPill
            )
            return ImageRect(origin: origin, size: size)
        case let .stepBadge(center, _):
            let r = stepBadgeRadius
            return ImageRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        }
    }

    public func translated(by delta: ImagePoint) -> Annotation {
        var copy = self
        switch kind {
        case let .arrow(start, end, curvature):
            copy.kind = .arrow(start: start + delta, end: end + delta, curvature: curvature)
        case let .rectangle(rect):
            copy.kind = .rectangle(rect: rect.translated(by: delta))
        case let .ellipse(rect):
            copy.kind = .ellipse(rect: rect.translated(by: delta))
        case let .highlight(points):
            copy.kind = .highlight(points: points.map { $0 + delta })
        case let .pen(points):
            copy.kind = .pen(points: points.map { $0 + delta })
        case let .text(origin, text, maxWidth, backgroundPill):
            copy.kind = .text(
                origin: origin + delta,
                text: text,
                maxWidth: maxWidth,
                backgroundPill: backgroundPill
            )
        case let .stepBadge(center, number):
            copy.kind = .stepBadge(center: center + delta, number: number)
        case let .redact(rect, mode):
            copy.kind = .redact(rect: rect.translated(by: delta), mode: mode)
        }
        return copy
    }

    public func resized(
        handle: ResizeHandle,
        to point: ImagePoint,
        lockAspect: Bool = false
    ) -> Annotation {
        var copy = self
        switch kind {
        case let .rectangle(rect):
            copy.kind = .rectangle(rect: rect.resized(handle: handle, to: point, minimumSize: 4, lockAspect: lockAspect))
        case let .ellipse(rect):
            copy.kind = .ellipse(rect: rect.resized(handle: handle, to: point, minimumSize: 4, lockAspect: lockAspect))
        case let .redact(rect, mode):
            copy.kind = .redact(
                rect: rect.resized(handle: handle, to: point, minimumSize: 8, lockAspect: lockAspect),
                mode: mode
            )
        case .arrow, .highlight, .pen, .text, .stepBadge:
            break
        }
        return copy
    }

    public func editingArrowEndpoint(
        _ endpoint: ArrowEndpoint,
        to point: ImagePoint,
        snapAngle: Bool = false
    ) -> Annotation {
        guard case let .arrow(start, end, curvature) = kind else {
            return self
        }
        var copy = self
        switch endpoint {
        case .start:
            let target = snapAngle ? Self.snappedPoint(from: end, to: point) : point
            copy.kind = .arrow(start: target, end: end, curvature: curvature)
        case .end:
            let target = snapAngle ? Self.snappedPoint(from: start, to: point) : point
            copy.kind = .arrow(start: start, end: target, curvature: curvature)
        case .control:
            let rawCurvature = Self.arrowCurvature(forApex: point, start: start, end: end)
            let snapped = abs(rawCurvature) < 4 ? 0 : rawCurvature
            copy.kind = .arrow(start: start, end: end, curvature: snapped)
        }
        return copy
    }

    private static func arrowCurvature(
        forApex point: ImagePoint,
        start: ImagePoint,
        end: ImagePoint
    ) -> CGFloat {
        arrowCurvature(start: start, end: end, controlPoint: point) * 2.0
    }

    public static func snappedPoint(from anchor: ImagePoint, to target: ImagePoint) -> ImagePoint {
        let dx = target.x - anchor.x
        let dy = target.y - anchor.y
        let distance = hypot(dx, dy)
        guard distance > 0.001 else { return target }
        let angle = atan2(dy, dx)
        let step = CGFloat.pi / 4.0
        let snapped = (angle / step).rounded() * step
        return ImagePoint(
            x: anchor.x + cos(snapped) * distance,
            y: anchor.y + sin(snapped) * distance
        )
    }

    public func hitTest(point: ImagePoint, tolerance: CGFloat = 10) -> Bool {
        let hitTol = max(4, tolerance)
        switch kind {
        case let .arrow(start, end, curvature):
            let ctrl = Self.arrowControlPoint(start: start, end: end, curvature: curvature)
            let threshold = max(hitTol, style.strokeWidth * 0.8 + 4)
            let segments = 24
            var prev = start
            for i in 1...segments {
                let t = CGFloat(i) / CGFloat(segments)
                let curr = Self.arrowQuadraticPoint(start: start, control: ctrl, end: end, t: t)
                if Self.distanceFromPoint(point, toSegmentStart: prev, end: curr) <= threshold {
                    return true
                }
                prev = curr
            }
            return false

        case let .rectangle(rect):
            let norm = rect.normalized
            let edgeTol = max(hitTol, style.strokeWidth * 0.5 + 4)
            if style.fillColor != nil {
                return norm.outsetBy(dx: edgeTol * 0.5, dy: edgeTol * 0.5).contains(point)
            }
            let outer = norm.outsetBy(dx: edgeTol, dy: edgeTol)
            guard outer.contains(point) else { return false }
            let inner = norm.insetBy(dx: edgeTol, dy: edgeTol)
            if norm.width <= edgeTol * 2 || norm.height <= edgeTol * 2 {
                return true
            }
            return !inner.contains(point)

        case let .ellipse(rect):
            let norm = rect.normalized
            guard norm.width > 0.5, norm.height > 0.5 else {
                return norm.center.distance(to: point) <= hitTol
            }
            let rx = norm.width * 0.5
            let ry = norm.height * 0.5
            let dx = point.x - norm.midX
            let dy = point.y - norm.midY
            let edgeTol = max(hitTol, style.strokeWidth * 0.5 + 4)

            if style.fillColor != nil {
                let nx = dx / (rx + edgeTol * 0.5)
                let ny = dy / (ry + edgeTol * 0.5)
                return nx * nx + ny * ny <= 1.0
            }

            let outerNx = dx / (rx + edgeTol)
            let outerNy = dy / (ry + edgeTol)
            guard outerNx * outerNx + outerNy * outerNy <= 1.0 else {
                return false
            }
            if rx <= edgeTol || ry <= edgeTol {
                return true
            }
            let innerNx = dx / (rx - edgeTol)
            let innerNy = dy / (ry - edgeTol)
            return innerNx * innerNx + innerNy * innerNy >= 1.0

        case let .highlight(points), let .pen(points):
            guard let first = points.first else { return false }
            let threshold = max(hitTol, style.strokeWidth * 0.5 + 4)
            if points.count == 1 {
                return first.distance(to: point) <= threshold
            }
            for idx in 0..<(points.count - 1) {
                if Self.distanceFromPoint(point, toSegmentStart: points[idx], end: points[idx + 1]) <= threshold {
                    return true
                }
            }
            return false

        case .text:
            return boundingRect.outsetBy(dx: hitTol * 0.5, dy: hitTol * 0.5).contains(point)

        case let .stepBadge(center, _):
            return center.distance(to: point) <= stepBadgeRadius + hitTol * 0.5

        case let .redact(rect, _):
            return rect.normalized.outsetBy(dx: hitTol * 0.5, dy: hitTol * 0.5).contains(point)
        }
    }

    public static func distanceFromPoint(
        _ p: ImagePoint,
        toSegmentStart a: ImagePoint,
        end b: ImagePoint
    ) -> CGFloat {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let lenSq = abx * abx + aby * aby
        guard lenSq > 0.00001 else {
            return p.distance(to: a)
        }
        let apx = p.x - a.x
        let apy = p.y - a.y
        let t = min(max((apx * abx + apy * aby) / lenSq, 0), 1)
        let proj = ImagePoint(x: a.x + abx * t, y: a.y + aby * t)
        return p.distance(to: proj)
    }
}
